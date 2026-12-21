// Razorpay Route over plain fetch, TEST MODE ONLY. Bank details are never
// handled here: Razorpay holds them, and we keep the linked account id.
const BASE = 'https://api.razorpay.com';

class RazorpayError extends Error {
  /// definite: Razorpay refused the request, so nothing happened. Otherwise the
  /// outcome is unknown and the same idempotency key must be used again.
  constructor(message, { definite = false, httpStatus = null } = {}) {
    super(message);
    this.definite = definite;
    this.httpStatus = httpStatus;
  }
}

function credentials() {
  const id = process.env.RAZORPAY_KEY_ID;
  const secret = process.env.RAZORPAY_KEY_SECRET;
  if (!id || !secret) throw new RazorpayError('Razorpay keys are not set');
  if (!id.startsWith('rzp_test_')) {
    throw new RazorpayError('Route payouts run in Razorpay test mode only; refusing a key that is not rzp_test_');
  }
  return 'Basic ' + Buffer.from(`${id}:${secret}`).toString('base64');
}

async function request(method, path, { body, headers = {} } = {}) {
  const authorization = credentials();
  let res;
  try {
    res = await fetch(`${BASE}${path}`, {
      method,
      headers: { Authorization: authorization, 'Content-Type': 'application/json', ...headers },
      body: body ? JSON.stringify(body) : undefined,
      signal: AbortSignal.timeout(20000),
    });
  } catch (err) {
    throw new RazorpayError(`Could not reach Razorpay: ${err.message}`);
  }
  const data = await res.json().catch(() => null);
  if (!res.ok) {
    // 400 and 422 say the request itself was refused. A login, rate-limit,
    // in-progress or server error says nothing about an earlier attempt.
    throw new RazorpayError(data?.error?.description || `Razorpay answered ${res.status}`, {
      definite: res.status === 400 || res.status === 422,
      httpStatus: res.status,
    });
  }
  if (!data) throw new RazorpayError('Razorpay sent an unreadable answer');
  return data;
}

// TODO(Razorpay Route): Route has to be switched on for the account, and each
// linked account activated, before transfers to it succeed.
async function createLinkedAccount(details) {
  const account = await request('POST', '/v2/accounts', {
    body: {
      email: details.email,
      phone: details.phone,
      type: 'route',
      legal_business_name: details.legalName,
      business_type: details.businessType,
      profile: {
        category: details.category,
        subcategory: details.subcategory,
        addresses: {
          registered: {
            street1: details.street, city: details.city, state: details.state,
            postal_code: details.postalCode, country: 'IN',
          },
        },
      },
    },
  });
  return account.id;
}

/// `key` must be the same for every retry of one attempt, with the same body.
// TODO(Razorpay Route): the docs give no expiry for idempotency keys; confirm
// how long a pending payout may safely be retried with the same one.
function createTransfer({ account, paise, key, payoutId }) {
  return request('POST', '/v1/transfers', {
    headers: { 'X-Transfer-Idempotency': key },
    body: { account, amount: paise, currency: 'INR', notes: { payout_id: payoutId, transfer_key: key } },
  });
}

/// The transfer ids inside one linked-account settlement.
async function settlementTransfers(settlementId) {
  const data = await request('GET', `/v1/transfers?recipient_settlement_id=${encodeURIComponent(settlementId)}`);
  return (data.items || []).map((t) => t.id);
}

module.exports = { createLinkedAccount, createTransfer, settlementTransfers, RazorpayError };
