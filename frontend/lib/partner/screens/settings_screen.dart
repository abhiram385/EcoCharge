import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../partner_api.dart';
import '../partner_provider.dart';
import 'partner_ui.dart';

/// Business profile and the organisation's rules. Saving asks for a fresh code.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final api = PartnerApi();
    final org = context.watch<PartnerProvider>().current?.orgId;
    return PartnerPage(
      title: 'Business settings',
      child: PartnerList<Map<String, dynamic>>(
        key: ValueKey(org),
        load: () async => (await api.get('/orgs/$org'))['org'] as Map<String, dynamic>,
        children: (context, o, reload) => [
          Panel(children: [
            Heading(o['displayName']),
            Note(o['legalName']),
            Note(o['address'] ?? ''),
            Note('GST number: ${o['gstNumber'] ?? 'not given'}'),
            Note('Manager refunds: up to ${money(o['managerRefundCapTxn'])} each, ${money(o['managerRefundCapDay'])} a day'),
            Note('No-show fee: ${money(o['noShowFee'])}'),
            Note('Booking hold: ${o['bookingHoldAmount'] == null ? 'standard' : money(o['bookingHoldAmount'])}'),
          ]),
          OutlinedButton.icon(
            icon: const Icon(Icons.edit_rounded),
            label: const Text('Edit'),
            onPressed: () async {
              final values = await showForm(context, 'Business settings', [
                Field('displayName', 'Name riders see', initial: o['displayName']),
                Field('legalName', 'Registered name', initial: o['legalName']),
                Field('address', 'Address', initial: o['address']),
                Field('gstNumber', 'GST number', initial: o['gstNumber'], optional: true),
                Field('managerRefundCapTxn', 'Manager refund limit per transaction (₹)',
                    type: FieldType.number, initial: o['managerRefundCapTxn']),
                Field('managerRefundCapDay', 'Manager refund limit per day (₹)',
                    type: FieldType.number, initial: o['managerRefundCapDay']),
                Field('noShowFee', 'No-show fee (₹)', type: FieldType.number, initial: o['noShowFee']),
                Field('bookingHoldAmount', 'Booking hold (₹, blank for standard)',
                    type: FieldType.number, initial: o['bookingHoldAmount'], optional: true),
              ]);
              if (values == null || !context.mounted) return;
              // A blank field means "clear it", so it is sent as null, not left out.
              final body = {
                ...values,
                'gstNumber': values['gstNumber'],
                'bookingHoldAmount': values['bookingHoldAmount'],
              };
              await runPartnerAction(context, () => api.patch('/orgs/$org', body), done: 'Saved');
              await reload();
            },
          ),
        ],
      ),
    );
  }
}
