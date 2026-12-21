import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../theme/app_theme.dart';
import '../partner_api.dart';
import '../partner_provider.dart';
import 'money_actions.dart';
import 'partner_ui.dart';

/// The last twelve months, newest first, as value -> label.
Map<String, String> _months() {
  final now = DateTime.now();
  return {
    for (var i = 0; i < 12; i++)
      DateFormat('yyyy-MM').format(DateTime(now.year, now.month - i)):
          DateFormat('MMMM yyyy').format(DateTime(now.year, now.month - i)),
  };
}

class EarningsScreen extends StatelessWidget {
  const EarningsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final api = PartnerApi();
    final org = context.watch<PartnerProvider>().current?.orgId;

    Future<Map<String, dynamic>> load() async => {
          'earnings': await api.get('/orgs/$org/earnings'),
          'payouts': (await api.get('/orgs/$org/payouts'))['payouts'],
          'org': (await api.get('/orgs/$org'))['org'],
        };

    Future<String?> pickMonth(String title) async {
      final values = await showForm(context, title, [
        Field('month', 'Month', type: FieldType.choice, options: _months()),
      ]);
      return values?['month'] as String?;
    }

    Future<void> statement() async {
      final month = await pickMonth('Download a statement');
      if (month == null || !context.mounted) return;
      await shareCsv(context, '/orgs/$org/statements/$month', 'ecocharge-statement-$month.csv');
    }

    Future<void> invoice() async {
      final month = await pickMonth('Invoice for');
      if (month == null || !context.mounted) return;
      final result = await runPartnerAction(context, () => api.get('/orgs/$org/invoices/$month'));
      if (result is! Map || !context.mounted) return;
      final i = result['invoice'];
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Invoice ${i['number']}'),
          content: SelectableText([
            'From: ${i['supplier']['name']}',
            'GST number: ${i['supplier']['gstNumber'] ?? 'not given'}',
            'To: ${i['recipient']['name']}',
            '',
            'Rider sales: ${money(i['riderSales'])}',
            'Refunds: ${money(i['riderRefunds'])}',
            'GST on sales: ${money(i['gstOnSales'])}',
            'Commission: ${money(i['commission'])}',
            'Amount due to you: ${money(i['amountDue'])}',
            '',
            i['note'],
          ].join('\n')),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
        ),
      );
    }

    Future<void> payoutAccount(Map<String, dynamic> details, Future<void> Function() reload) async {
      final exists = details['razorpayLinkedAccountId'] != null;
      final values = await showForm(context, 'Payout account', [
        const Field('razorpayLinkedAccountId', 'Existing Razorpay linked account id (acc_…)', optional: true),
        if (!exists) ...const [
          Field('email', 'Or open one: business email', optional: true),
          Field('phone', 'Business phone', optional: true),
          Field('businessType', 'Business type, e.g. proprietorship', optional: true),
          Field('category', 'Razorpay category, e.g. utilities', optional: true),
          Field('subcategory', 'Razorpay subcategory', optional: true),
          Field('street', 'Street', optional: true),
          Field('city', 'City', optional: true),
          Field('state', 'State', optional: true),
          Field('postalCode', 'PIN code', optional: true),
        ],
      ]);
      if (values == null || !context.mounted) return;
      await runPartnerAction(context, () => api.post('/orgs/$org/payout-account', values), done: 'Saved');
      await reload();
    }

    return PartnerPage(
      title: 'Money',
      child: PartnerList<Map<String, dynamic>>(
        key: ValueKey(org),
        load: load,
        children: (context, data, reload) {
          final e = data['earnings'];
          final t = e['totals'];
          final details = data['org'] as Map<String, dynamic>;
          return [
            Panel(children: [
              Heading('Owed to you: ${money(e['balanceOwed'])}'),
              Note('Next payout: ${when(e['nextPayoutAt'])}'),
              if (details['payoutsOnHold'] == true) const Note('Payouts are on hold.', color: AppColors.error),
              Note(details['razorpayLinkedAccountId'] == null
                  ? 'Add a payout account to be paid.'
                  : 'Paid to ${details['razorpayLinkedAccountId']}. Bank details are held by Razorpay.'),
              TextButton(
                onPressed: () => payoutAccount(details, reload),
                child: Text(details['razorpayLinkedAccountId'] == null ? 'Set up payouts' : 'Change payout account'),
              ),
            ]),
            Panel(children: [
              const Heading('This month'),
              Note('Rider sales ${money(t['gross'])} · refunds ${money(t['refunded'])}'),
              Note('GST ${money(t['tax'])} · commission ${money(t['commission'])}'),
              Heading('Your share ${money(t['net'])}'),
            ]),
            Wrap(spacing: 8, runSpacing: 8, children: [
              OutlinedButton.icon(
                  onPressed: statement, icon: const Icon(Icons.table_view_rounded), label: const Text('Statement')),
              OutlinedButton.icon(
                  onPressed: invoice, icon: const Icon(Icons.receipt_long_rounded), label: const Text('Invoice')),
            ]),
            const SizedBox(height: 12),
            const Heading('By outlet'),
            if ((e['byOutlet'] as List).isEmpty) const Note('No sales yet this month.'),
            for (final o in e['byOutlet'] as List)
              Panel(children: [Heading(o['name']), Note('Sales ${money(o['gross'])} · your share ${money(o['net'])}')]),
            const Heading('By day'),
            for (final d in (e['byDay'] as List).reversed)
              Note('${d['date']} · sales ${money(d['gross'])} · your share ${money(d['net'])}'),
            const SizedBox(height: 12),
            const Heading('Payouts'),
            if ((data['payouts'] as List).isEmpty) const Note('None yet.'),
            for (final p in data['payouts'] as List)
              Panel(children: [
                Heading('${money(p['net'])} · ${p['status']}'),
                Note('Week to ${when(p['periodEnd'])}'),
                if (p['error'] != null) Note(p['error'], color: AppColors.error),
              ]),
          ];
        },
      ),
    );
  }
}
