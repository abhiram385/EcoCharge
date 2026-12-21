import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../partner_api.dart';
import '../partner_provider.dart';
import 'partner_ui.dart';

class TeamScreen extends StatefulWidget {
  const TeamScreen({super.key});

  @override
  State<TeamScreen> createState() => _TeamScreenState();
}

class _TeamScreenState extends State<TeamScreen> {
  final _api = PartnerApi();

  String get _org => context.read<PartnerProvider>().current!.orgId;

  Future<Map<String, dynamic>> _load() async {
    final org = _org;
    final members = await _api.get('/orgs/$org/members');
    final stations = await _api.get('/orgs/$org/stations');
    final swaps = await _api.get('/orgs/$org/swap-points');
    return {
      'members': members['members'],
      'stations': {for (final o in stations['outlets'] as List) o['id'] as String: o['name'] as String},
      'swaps': {for (final o in swaps['outlets'] as List) o['id'] as String: o['name'] as String},
    };
  }

  List<Field> _outletFields(Map<String, dynamic> data, [Map<String, dynamic>? member]) => [
        Field('stationIds', 'Stations they run',
            type: FieldType.many,
            optional: true,
            options: data['stations'] as Map<String, String>,
            initial: member == null ? null : List<String>.from(member['outlets']['stationIds'])),
        Field('swapPointIds', 'Swap points they run',
            type: FieldType.many,
            optional: true,
            options: data['swaps'] as Map<String, String>,
            initial: member == null ? null : List<String>.from(member['outlets']['swapPointIds'])),
      ];

  @override
  Widget build(BuildContext context) => PartnerPage(
        title: 'Team',
        child: PartnerList<Map<String, dynamic>>(
          load: _load,
          children: (context, data, reload) => [
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: OutlinedButton.icon(
                onPressed: () async {
                  final values = await showForm(context, 'Invite a manager', [
                    const Field('phone', 'Their phone number, with country code'),
                    ..._outletFields(data),
                  ]);
                  if (values == null || !context.mounted) return;
                  await runPartnerAction(context, () => _api.post('/orgs/$_org/members', values), done: 'Invited');
                  await reload();
                },
                icon: const Icon(Icons.person_add_alt_1_rounded),
                label: const Text('Invite a manager'),
              ),
            ),
            for (final m in data['members'] as List)
              Panel(children: [
                Heading(m['name'] ?? m['phone']),
                Note('${m['role'] == 'retailer' ? 'Owner' : 'Outlet manager'} · ${m['phone']} · ${m['status']}'),
                if (m['role'] != 'retailer') ...[
                  Note([
                    for (final id in m['outlets']['stationIds']) (data['stations'] as Map)[id],
                    for (final id in m['outlets']['swapPointIds']) (data['swaps'] as Map)[id],
                  ].join(', ')),
                  Wrap(spacing: 4, children: [
                    TextButton(
                      onPressed: () async {
                        final values =
                            await showForm(context, 'Assigned outlets', _outletFields(data, m as Map<String, dynamic>));
                        if (values == null || !context.mounted) return;
                        await runPartnerAction(context, () => _api.patch('/members/${m['id']}', values));
                        await reload();
                      },
                      child: const Text('Assign outlets'),
                    ),
                    TextButton(
                      onPressed: () async {
                        final sure = await confirmDialog(
                            context, 'Remove from team?', 'They lose access straight away.',
                            yes: 'Remove');
                        if (!sure || !context.mounted) return;
                        await runPartnerAction(context, () => _api.delete('/members/${m['id']}'));
                        await reload();
                      },
                      child: const Text('Remove'),
                    ),
                  ]),
                ],
              ]),
          ],
        ),
      );
}
