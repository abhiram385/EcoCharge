// Small request-field checks that throw 400 with a readable message.
const { HttpError } = require('./httpError');

function text(value, name, { max = 200, required = true } = {}) {
  if (value === undefined || value === null || value === '') {
    if (required) throw new HttpError(400, `${name} is required`);
    return null;
  }
  if (typeof value !== 'string' || value.trim().length === 0 || value.length > max) {
    throw new HttpError(400, `${name} must be text of up to ${max} characters`);
  }
  return value.trim();
}

function number(value, name, { min = 0, max = 1e9, required = true } = {}) {
  if (value === undefined || value === null || value === '') {
    if (required) throw new HttpError(400, `${name} is required`);
    return null;
  }
  const n = Number(value);
  if (!Number.isFinite(n) || n < min || n > max) {
    throw new HttpError(400, `${name} must be a number from ${min} to ${max}`);
  }
  return n;
}

function date(value, name, { required = true } = {}) {
  if (value === undefined || value === null || value === '') {
    if (required) throw new HttpError(400, `${name} is required`);
    return null;
  }
  const at = new Date(value);
  if (Number.isNaN(at.getTime())) throw new HttpError(400, `${name} must be a date and time`);
  return at;
}

module.exports = { text, number, date };
