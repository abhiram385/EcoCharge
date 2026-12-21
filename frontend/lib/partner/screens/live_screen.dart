import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../theme/app_theme.dart';
import '../partner_api.dart';
import '../partner_provider.dart';
import 'money_actions.dart';
import 'partner_ui.dart';
import 'scan_screen.dart';

/// What the check-in QR code on a rider's booking holds.
const bookingCodePrefix = 'ecocharge-booking:';

String riderLine(Map<String, dynamic> rider) {
  final vehicle = rider['vehicle'] as Map<String, dynamic>?;
  return [
    rider['firstName'],
    if (rider['phoneLast4'] != null) '•••• ${rider['phoneLast4']}',
    if (vehicle != null) '${vehicle['model']} ${vehicle['plate']}',
  ].join(' · ');
}

/// One station, refreshed every 10 seconds.
class LiveScreen extends StatelessWidget {
  final String stationId;
  final String name;
  const LiveScreen({super.key, required this.stationId, required this.name});

  @override
  Widget build(BuildContext context) {
    final api = PartnerApi();
    final partner = context.watch<PartnerProvider>();

    Future<void> act(Future<dynamic> Function() action, Future<void> Function() reload, [String? done]) async {
      await runPartnerAction(context, action, done: done);
      await reload();
    }

    Future<void> forceStop(String id, Future<void> Function() reload) async {
      final values = await showForm(context, 'Stop this session', const [
        Field('reason', 'Reason (the rider will see it)'),
        Field('fault', 'The charger failed', type: FieldType.toggle),
      ]);
      if (values == null || !context.mounted) return;
      await act(() => api.post('/sessions/$id/force-stop', values), reload, 'Stopped');
    }

    return PartnerPage(
      title: name,
      child: PartnerList<Map<String, dynamic>>(
        pollEvery: const Duration(seconds: 10),
        load: () async => await api.get('/stations/$stationId/live') as Map<String, dynamic>,
        children: (context, data, reload) => [
          Panel(children: [Heading('Today: ${money(data['takingsToday'])}')]),
          if (partner.can('booking.manage'))
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: OutlinedButton.icon(
                onPressed: () async {
                  final code = await scanCode(context, 'Check a rider in');
                  if (code == null || !context.mounted) return;
                  final id = code.startsWith(bookingCodePrefix) ? code.substring(bookingCodePrefix.length) : code;
                  await act(() => api.post('/bookings/${Uri.encodeComponent(id)}/check-in'), reload, 'Checked in');
                },
                icon: const Icon(Icons.qr_code_scanner_rounded),
                label: const Text('Scan a booking'),
              ),
            ),
          for (final c in data['connectors'] as List) _connector(context, c, partner, forceStop, reload),
          const Heading('Bookings in the next 24 hours'),
          if ((data['bookings'] as List).isEmpty) const Note('None.'),
          for (final b in data['bookings'] as List)
            Panel(children: [
              Heading('${when(b['slotStart'])}${b['checkedInAt'] != null ? ' · checked in' : ''}'),
              Note(riderLine(b['rider'])),
              if (partner.can('booking.manage'))
                Wrap(spacing: 4, children: [
                  if (b['canCheckIn'] == true)
                    TextButton(
                      onPressed: () => act(() => api.post('/bookings/${b['id']}/check-in'), reload, 'Checked in'),
                      child: const Text('Check in'),
                    ),
                  if (b['canMarkNoShow'] == true)
                    TextButton(
                      onPressed: () => act(() => api.post('/bookings/${b['id']}/no-show'), reload, 'Marked'),
                      child: const Text('Mark no-show'),
                    ),
                ]),
            ]),
          const Heading('Ended in the last 24 hours'),
          if ((data['recentSessions'] as List).isEmpty) const Note('None.'),
          for (final s in data['recentSessions'] as List)
            Panel(children: [
              Heading('${money(s['cost'])} · ${s['energyKwh']} kWh'),
              Note('${when(s['stoppedAt'])} · ${riderLine(s['rider'])}'),
              if (s['stopReason'] != null) Note('Stopped: ${s['stopReason']}'),
              if ((s['unpaid'] as num) > 0) Note('Unpaid: ${money(s['unpaid'])}', color: AppColors.error),
              if ((s['refunded'] as num) > 0) Note('Refunded: ${money(s['refunded'])}'),
              if (partner.can('refund.create') && (s['cost'] as num) - (s['refunded'] as num) > 0)
                TextButton(
                  onPressed: () => refundDialog(context,
                      sessionId: s['id'] as String, left: (s['cost'] as num) - (s['refunded'] as num), reload: reload),
                  child: const Text('Refund'),
                ),
            ]),
        ],
      ),
    );
  }

  Widget _connector(BuildContext context, Map<String, dynamic> c, PartnerProvider partner,
      Future<void> Function(String, Future<void> Function()) forceStop, Future<void> Function() reload) {
    final session = c['session'] as Map<String, dynamic>?;
    return Panel(children: [
      Heading('${c['connectorType']} · ${c['powerKw']} kW · ${c['status']}'),
      if (c['statusReason'] != null) Note('${c['statusReason']} · back ${when(c['statusUntil'])}'),
      if (session != null) ...[
        Note(riderLine(session['rider'])),
        const SizedBox(height: 6),
        LinearProgressIndicator(value: (session['batteryPct'] as num) / 100, color: AppColors.leafDark),
        Note('${session['batteryPct']}% of ${session['targetPct']}% · ${session['energyKwh']} kWh · ${money(session['cost'])}'),
        if (partner.can('session.forceStop'))
          TextButton(onPressed: () => forceStop(session['id'] as String, reload), child: const Text('Force stop')),
      ],
    ]);
  }
}
