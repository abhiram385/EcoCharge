import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../services/api_service.dart';
import '../partner_api.dart';
import '../partner_provider.dart';
import 'partner_ui.dart';

class TariffsScreen extends StatelessWidget {
  const TariffsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final api = PartnerApi();
    final partner = context.watch<PartnerProvider>();
    final org = partner.current?.orgId;
    final owner = partner.can('tariff.set');

    /// The server asks for a second yes when a price moves by more than half.
    Future<void> send(String path, Map<String, dynamic> body, Future<void> Function() reload) async {
      var confirmNeeded = false;
      await runPartnerAction(context, () async {
        try {
          return await api.post(path, body);
        } on ApiException catch (e) {
          if (e.body['code'] != 'confirm_large_change') rethrow;
          confirmNeeded = true;
          return null;
        }
      });
      if (confirmNeeded && context.mounted) {
        final sure = await confirmDialog(context, 'Large price change', 'This changes the price by more than half.',
            yes: 'Change it');
        if (sure && context.mounted) {
          await runPartnerAction(context, () => api.post(path, {...body, 'confirmLargeChange': true}));
        }
      }
      await reload();
    }

    Future<void> change(Map<String, dynamic> item, Future<void> Function() reload) async {
      final values = await showForm(context, item['label'] as String, [
        Field('price', 'New price per ${item['unit']}, including GST (₹)', type: FieldType.number),
        const Field('effectiveAt', 'Start time (next full hour if empty)', type: FieldType.dateTime, optional: true),
        const Field('offStart', 'Off-peak from, like 22:00 (optional)', optional: true),
        const Field('offEnd', 'Off-peak until, like 06:00', optional: true),
        const Field('offPrice', 'Off-peak price (₹)', type: FieldType.number, optional: true),
      ]);
      if (values == null || !context.mounted) return;
      final start = values.remove('offStart');
      final end = values.remove('offEnd');
      final price = values.remove('offPrice');
      await send('/tariffs', {
        ...values,
        if (item['connectorId'] != null) 'connectorId': item['connectorId'],
        if (item['swapPackId'] != null) 'swapPackId': item['swapPackId'],
        if (start != null && end != null && price != null)
          'timeBands': [
            {'start': start, 'end': end, 'price': price}
          ],
      }, reload);
    }

    return PartnerPage(
      title: 'Prices',
      child: PartnerList<Map<String, dynamic>>(
        key: ValueKey(org),
        load: () async => await api.get('/tariffs', {'orgId': '$org'}) as Map<String, dynamic>,
        children: (context, data, reload) => [
          const Note('A new price starts on the hour. Sessions already running and existing bookings keep theirs.'),
          const SizedBox(height: 8),
          for (final item in data['items'] as List)
            Panel(children: [
              Heading(item['label']),
              Note('Now ${money(item['price'])} per ${item['unit']}'),
              for (final t in item['changes'] as List) ...[
                Note('${t['status'] == 'proposed' ? 'Proposed' : 'Coming'}: ${money(t['price'])} from ${when(t['effectiveAt'])}'
                    '${(t['timeBands'] as List).map((b) => ', ${money(b['price'])} from ${b['start']} to ${b['end']}').join()}'),
                if (t['status'] == 'proposed' && owner)
                  Wrap(spacing: 4, children: [
                    TextButton(
                        onPressed: () => send('/tariffs/${t['id']}/approve', {}, reload), child: const Text('Approve')),
                    TextButton(
                        onPressed: () => send('/tariffs/${t['id']}/reject', {}, reload), child: const Text('Reject')),
                  ]),
              ],
              TextButton(
                onPressed: () => change(item as Map<String, dynamic>, reload),
                child: Text(owner ? 'Change price' : 'Propose a price'),
              ),
            ]),
        ],
      ),
    );
  }
}
