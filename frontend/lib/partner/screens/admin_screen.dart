import 'package:flutter/material.dart';
import '../partner_api.dart';
import 'partner_ui.dart';
import 'scan_screen.dart';

/// EcoCharge staff: approve applications and outlets.
class AdminScreen extends StatelessWidget {
  const AdminScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final api = PartnerApi();

    Future<void> decide(String path, bool approve, Future<void> Function() reload) async {
      Map<String, dynamic>? body = const {};
      if (!approve) {
        body = await showForm(context, 'Why not?', const [Field('reason', 'Reason')]);
        if (body == null || !context.mounted) return;
      }
      await runPartnerAction(context, () => api.adminPost('$path/${approve ? 'approve' : 'reject'}', body));
      await reload();
    }

    Widget buttons(String path, Future<void> Function() reload) => Wrap(spacing: 4, children: [
          TextButton(onPressed: () => decide(path, true, reload), child: const Text('Approve')),
          TextButton(onPressed: () => decide(path, false, reload), child: const Text('Reject')),
        ]);

    /// Permanent: a stolen pack can never be handed out again.
    Future<void> flagStolen() async {
      final serial = await scanCode(context, 'Stolen pack');
      if (serial == null || !context.mounted) return;
      final found = await runPartnerAction(context, () => api.adminGet('/packs?serial=${Uri.encodeComponent(serial)}'));
      if (found is! Map || !context.mounted) return;
      final packs = found['packs'] as List;
      if (packs.isEmpty) return say(context, 'No pack with that serial');
      final sure = await confirmDialog(context, 'Flag $serial as stolen?', 'This cannot be undone.', yes: 'Flag it');
      if (!sure || !context.mounted) return;
      await runPartnerAction(context, () => api.adminPost('/packs/${packs.first['id']}/flag-stolen'), done: 'Flagged');
    }

    return PartnerPage(
      title: 'Staff approvals',
      child: PartnerList<List<dynamic>>(
        load: () async => [
          (await api.adminGet('/applications'))['applications'],
          (await api.adminGet('/outlets'))['outlets'],
          (await api.adminGet('/payouts'))['payouts'],
        ],
        children: (context, data, reload) => [
          const Heading('Applications'),
          if ((data[0] as List).isEmpty) const Note('Nothing waiting.'),
          for (final a in data[0] as List)
            Panel(children: [
              Heading(a['displayName']),
              Note('${a['legalName']} · ${a['ownerPhone']}'),
              Note('${a['address']} · GST ${a['gstNumber'] ?? 'not given'}'),
              Note('Runs: ${(a['outletKinds'] as List).join(', ')}'),
              buttons('/applications/${a['id']}', reload),
            ]),
          const Heading('Outlets'),
          if ((data[1] as List).isEmpty) const Note('Nothing waiting.'),
          for (final o in data[1] as List)
            Panel(children: [
              Heading(o['name']),
              Note('${o['orgName']} · ${o['address']}, ${o['city']}'),
              Note('Map position ${o['latitude']}, ${o['longitude']}'),
              buttons('/outlets/${o['id']}', reload),
            ]),
          const Heading('Failed payouts'),
          if ((data[2] as List).isEmpty) const Note('None.'),
          for (final p in data[2] as List)
            Panel(children: [
              Heading('${p['orgName']} · ${money(p['net'])}'),
              Note('${p['error']}'),
              TextButton(
                onPressed: () async {
                  await runPartnerAction(context, () => api.adminPost('/payouts/${p['id']}/retry'));
                  await reload();
                },
                child: const Text('Retry now'),
              ),
            ]),
          OutlinedButton.icon(
              onPressed: flagStolen, icon: const Icon(Icons.gpp_bad_rounded), label: const Text('Flag a stolen pack')),
        ],
      ),
    );
  }
}
