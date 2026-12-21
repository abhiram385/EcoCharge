import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../theme/app_theme.dart';
import '../partner_api.dart';
import '../partner_provider.dart';
import 'live_screen.dart' show riderLine;
import 'money_actions.dart';
import 'partner_ui.dart';
import 'scan_screen.dart';

const _actions = {
  'receive': 'Receive',
  'mark_charged': 'Mark charged',
  'quarantine': 'Quarantine',
  'retire': 'Retire',
};

/// Battery packs at one swap point.
class StockScreen extends StatelessWidget {
  final String swapPointId;
  final String name;
  const StockScreen({super.key, required this.swapPointId, required this.name});

  @override
  Widget build(BuildContext context) {
    final api = PartnerApi();
    final partner = context.watch<PartnerProvider>();
    final manage = partner.can('inventory.manage');

    Future<void> scan(Map<String, dynamic> data, Future<void> Function() reload) async {
      final serial = await scanCode(context, 'Scan a pack');
      if (serial == null || !context.mounted) return;
      final types = {for (final t in data['packTypes'] as List) t['id'] as String: '${t['packType']}'};
      final values = await showForm(context, 'Pack $serial', [
        const Field('action', 'What happened', type: FieldType.choice, options: _actions),
        if (types.length > 1)
          Field('swapPackId', 'Pack type (when receiving)', type: FieldType.choice, options: types),
        const Field('stateOfHealthPct', 'State of health, percent (optional)', type: FieldType.number, optional: true),
      ]);
      if (values == null || !context.mounted) return;
      final result = await runPartnerAction(
          context, () => api.post('/packs/scan', {...values, 'serial': serial, 'swapPointId': swapPointId}));
      if (result is Map && context.mounted) say(context, 'Pack is now ${result['pack']['state']}');
      await reload();
    }

    return PartnerPage(
      title: name,
      child: PartnerList<Map<String, dynamic>>(
        pollEvery: const Duration(seconds: 10),
        load: () async => await api.get('/swap-points/$swapPointId/inventory') as Map<String, dynamic>,
        children: (context, data, reload) => [
          Panel(children: [Heading('Today: ${money(data['takingsToday'])}')]),
          if (manage)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: OutlinedButton.icon(
                onPressed: () => scan(data, reload),
                icon: const Icon(Icons.qr_code_scanner_rounded),
                label: const Text('Scan a pack'),
              ),
            ),
          for (final t in data['packTypes'] as List)
            Panel(children: [
              Heading('${t['packType']} · ${t['availableCount']} of ${t['totalCount']} charged'),
              if (t['lowStock'] == true) const Note('Low stock', color: AppColors.error),
            ]),
          const Heading('Packs here'),
          for (final p in data['packs'] as List)
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text('${p['serial']}'),
              subtitle: Text([
                '${p['state']}'.replaceAll('_', ' '),
                '${p['stateOfHealthPct']}% health',
                if (p['flaggedStolen'] == true) 'FLAGGED STOLEN',
              ].join(' · ')),
              trailing: manage && p['state'] == 'charging' && p['flaggedStolen'] != true
                  ? TextButton(
                      onPressed: () async {
                        await runPartnerAction(
                            context, () => api.post('/packs/scan', {'serial': p['serial'], 'action': 'mark_charged'}));
                        await reload();
                      },
                      child: const Text('Charged'),
                    )
                  : null,
            ),
          const Heading('Swaps in the last 24 hours'),
          if ((data['recentSwaps'] as List).isEmpty) const Note('None.'),
          for (final s in data['recentSwaps'] as List)
            Panel(children: [
              Heading(money(s['cost'])),
              Note('${when(s['createdAt'])} · ${riderLine(s['rider'])}'),
              if ((s['refunded'] as num) > 0) Note('Refunded: ${money(s['refunded'])}'),
              if (partner.can('refund.create') && (s['cost'] as num) - (s['refunded'] as num) > 0)
                TextButton(
                  onPressed: () => refundDialog(context,
                      swapId: s['id'] as String, left: (s['cost'] as num) - (s['refunded'] as num), reload: reload),
                  child: const Text('Refund'),
                ),
            ]),
        ],
      ),
    );
  }
}
