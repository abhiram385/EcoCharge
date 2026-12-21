import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../theme/app_theme.dart';
import '../partner_api.dart';
import '../partner_provider.dart';
import 'partner_ui.dart';

const _connectorTypes = {'CCS2': 'CCS2', 'CHAdeMO': 'CHAdeMO', 'Type2': 'Type2', 'GBT': 'GBT'};

/// Stations and swap points of the selected organisation.
class OutletsScreen extends StatefulWidget {
  const OutletsScreen({super.key});

  @override
  State<OutletsScreen> createState() => _OutletsScreenState();
}

class _OutletsScreenState extends State<OutletsScreen> {
  final _api = PartnerApi();

  Future<List<Map<String, dynamic>>> _load() async {
    final org = context.read<PartnerProvider>().current!.orgId;
    final stations = await _api.get('/orgs/$org/stations');
    final swaps = await _api.get('/orgs/$org/swap-points');
    return [
      for (final o in stations['outlets'] as List) {...o as Map<String, dynamic>, 'kind': 'stations'},
      for (final o in swaps['outlets'] as List) {...o as Map<String, dynamic>, 'kind': 'swap-points'},
    ];
  }

  List<Field> _outletFields([Map<String, dynamic>? o, bool locate = true]) => [
        Field('name', 'Name', initial: o?['name']),
        Field('address', 'Address', initial: o?['address']),
        Field('city', 'City', initial: o?['city']),
        if (locate) Field('latitude', 'Latitude', type: FieldType.number, initial: o?['latitude']),
        if (locate) Field('longitude', 'Longitude', type: FieldType.number, initial: o?['longitude']),
        Field('isOpen24h', 'Open 24 hours', type: FieldType.toggle, initial: o?['isOpen24h'] ?? true),
      ];

  Future<void> _add(Future<void> Function() reload) async {
    final org = context.read<PartnerProvider>().current!.orgId;
    final values = await showForm(context, 'New outlet', [
      const Field('kind', 'Type', type: FieldType.choice, options: {
        'stations': 'Charging station',
        'swap-points': 'Swap point',
      }),
      ..._outletFields(),
    ]);
    if (values == null || !mounted) return;
    final kind = values.remove('kind');
    await runPartnerAction(context, () => _api.post('/orgs/$org/$kind', values),
        done: 'Saved as a draft. Add its equipment, then submit it for review.');
    await reload();
  }

  Future<void> _change(Future<dynamic> Function() action, Future<void> Function() reload, [String? done]) async {
    await runPartnerAction(context, action, done: done);
    await reload();
  }

  Future<void> _connectorStatus(Map<String, dynamic> c, Future<void> Function() reload) async {
    final values = await showForm(context, 'Connector status', [
      Field('status', 'Status', type: FieldType.choice, initial: c['status'] == 'occupied' ? null : c['status'], options: const {
        'available': 'Available',
        'maintenance': 'Maintenance',
        'offline': 'Offline',
      }),
      const Field('reason', 'Reason (needed for maintenance)', optional: true),
      const Field('until', 'Expected back (needed for maintenance)', type: FieldType.dateTime, optional: true),
    ]);
    if (values == null || !mounted) return;
    await _change(() => _api.post('/connectors/${c['id']}/status', values), reload,
        values['status'] == 'maintenance' ? 'Saved. Affected bookings are cancelled and riders told.' : 'Saved');
  }

  @override
  Widget build(BuildContext context) {
    final partner = context.watch<PartnerProvider>();
    final reloadKey = ValueKey(partner.current?.orgId);
    return PartnerPage(
      title: 'Outlets',
      child: PartnerList<List<Map<String, dynamic>>>(
        key: reloadKey,
        load: _load,
        children: (context, outlets, reload) => [
          if (partner.can('outlet.create'))
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: OutlinedButton.icon(
                onPressed: () => _add(reload),
                icon: const Icon(Icons.add_location_alt_rounded),
                label: const Text('Add an outlet'),
              ),
            ),
          if (outlets.isEmpty) const Note('No outlets yet.'),
          for (final o in outlets) _outlet(o, partner, reload),
        ],
      ),
    );
  }

  Widget _outlet(Map<String, dynamic> o, PartnerProvider partner, Future<void> Function() reload) {
    final kind = o['kind'] as String;
    final id = o['id'] as String;
    final status = o['status'] as String;
    final locate = partner.can('outlet.locate');
    return Panel(children: [
      Row(children: [
        Expanded(child: Heading(o['name'] as String)),
        Chip(label: Text(status.replaceAll('_', ' '))),
      ]),
      Note('${kind == 'stations' ? 'Charging station' : 'Swap point'} · ${o['address'] ?? ''}'),
      for (final c in (o['connectors'] as List? ?? const []))
        ListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: Text('${c['connectorType']} · ${c['powerKw']} kW · ${money(c['pricePerKwh'])}/kWh'),
          subtitle: Text([
            c['status'],
            if (c['statusReason'] != null) c['statusReason'],
            if (c['statusUntil'] != null) 'back ${when(c['statusUntil'])}',
          ].join(' · ')),
          trailing: partner.can('connector.status')
              ? IconButton(
                  icon: const Icon(Icons.build_rounded, color: AppColors.skyBlue),
                  tooltip: 'Change status',
                  onPressed: () => _connectorStatus(c as Map<String, dynamic>, reload),
                )
              : null,
        ),
      for (final p in (o['packTypes'] as List? ?? const []))
        Note('${p['packType']} · ${p['capacityKwh']} kWh · ${money(p['pricePerSwap'])} · ${p['availableCount']} of ${p['totalCount']} charged'),
      Wrap(spacing: 4, children: [
        if (partner.can('outlet.update'))
          TextButton(
            onPressed: () async {
              final values = await showForm(context, 'Edit outlet', _outletFields(o, locate));
              if (values == null || !mounted) return;
              await _change(() => _api.patch('/$kind/$id', values), reload, 'Saved');
            },
            child: const Text('Edit'),
          ),
        if (partner.can('equipment.add') && kind == 'stations')
          TextButton(
            onPressed: () async {
              final values = await showForm(context, 'New connector', const [
                Field('connectorType', 'Type', type: FieldType.choice, options: _connectorTypes),
                Field('powerKw', 'Power (kW)', type: FieldType.number),
                Field('pricePerKwh', 'Price per kWh, including GST (₹)', type: FieldType.number),
              ]);
              if (values == null || !mounted) return;
              await _change(() => _api.post('/connectors', {...values, 'stationId': id}), reload);
            },
            child: const Text('Add connector'),
          ),
        if (partner.can('equipment.add') && kind == 'swap-points')
          TextButton(
            onPressed: () async {
              final values = await showForm(context, 'New pack type', const [
                Field('packType', 'Pack type', type: FieldType.choice, options: _connectorTypes),
                Field('capacityKwh', 'Capacity (kWh)', type: FieldType.number),
                Field('pricePerSwap', 'Price per swap, including GST (₹)', type: FieldType.number),
              ]);
              if (values == null || !mounted) return;
              await _change(() => _api.post('/swap-points/$id/pack-types', values), reload);
            },
            child: const Text('Add pack type'),
          ),
        if (partner.can('outlet.submit') && status == 'draft')
          TextButton(
            onPressed: () => _change(() => _api.post('/$kind/$id/submit'), reload, 'Sent for review'),
            child: const Text('Submit for review'),
          ),
        if (locate && (status == 'live' || status == 'paused'))
          TextButton(
            onPressed: () => _change(
                () => _api.patch('/$kind/$id', {'status': status == 'live' ? 'paused' : 'live'}), reload),
            child: Text(status == 'live' ? 'Pause' : 'Resume'),
          ),
      ]),
    ]);
  }
}
