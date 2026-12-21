import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../care/care_models.dart';
import '../../care/care_store.dart';
import '../../models/models.dart';
import '../../providers/auth_provider.dart';
import '../../services/api_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/aero/aero_background.dart';
import '../../widgets/aero/glass_panel.dart';
import '../home/home_shell.dart';
import '../swap/battery_swap_home_screen.dart';
import '../../widgets/reload_on_reconnect.dart';
import 'service_desk_screen.dart';

Color _gradeColor(AlertGrade grade) => switch (grade) {
      AlertGrade.advice => AppColors.skyBlue,
      AlertGrade.serviceSoon => AppColors.sunGlow,
      AlertGrade.stopSafely => AppColors.error,
    };

/// Battery health, alerts and aftersales care for one vehicle at a time.
class CareScreen extends StatefulWidget {
  final String? vehicleId;

  const CareScreen({super.key, this.vehicleId});

  @override
  State<CareScreen> createState() => _CareScreenState();
}

class _CareScreenState extends State<CareScreen> with ReloadOnReconnect {
  @override
  void onReconnect() => _load();

  final _api = ApiService();
  List<Vehicle> _vehicles = [];
  String? _selectedId;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _selectedId = widget.vehicleId;
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final userId = context.read<AuthProvider>().user?.id ?? 'unknown';
      await context.read<CareStore>().load(userId);
      final raw = await _api.getVehicles().timeout(const Duration(seconds: 30));
      _vehicles = raw.map((v) => Vehicle.fromJson(v)).toList();
      if (_vehicles.isNotEmpty && !_vehicles.any((v) => v.id == _selectedId)) {
        _selectedId = _vehicles.first.id;
      }
    } catch (_) {
      _error = 'Could not load your vehicles. Check your connection and try again.';
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _newTicket(String vehicleId) async {
    final store = context.read<CareStore>();
    final text = await showDialog<String>(
      context: context,
      builder: (_) => const _NewTicketDialog(),
    );
    if (text != null) await store.openTicket(vehicleId, text);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Battery care')),
      body: AeroBackground(bubbleCount: 3, child: _body(context)),
    );
  }

  Widget _body(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator(color: AppColors.skyBlue));
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(_error!, textAlign: TextAlign.center),
            TextButton(onPressed: _load, child: const Text('Retry')),
          ]),
        ),
      );
    }
    if (_vehicles.isEmpty) {
      return const Center(child: Text('Add a vehicle first to see its battery care.'));
    }

    final store = context.watch<CareStore>();
    final vehicle = _vehicles.firstWhere((v) => v.id == _selectedId);
    final health = DemoHealth.forVehicle(vehicle.id);
    final alerts = store.alertsFor(vehicle.id);
    final tickets = store.ticketsFor(vehicle.id);
    final date = DateFormat('d MMM, h:mm a');

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Wrap(spacing: 8, children: [
          for (final v in _vehicles)
            ChoiceChip(
              label: Text(v.regNumber?.isNotEmpty == true ? '${v.displayName} · ${v.regNumber}' : v.displayName),
              selected: v.id == vehicle.id,
              onSelected: (_) => setState(() => _selectedId = v.id),
            ),
        ]),
        const SizedBox(height: 16),
        GlassPanel(
          radius: 20,
          padding: const EdgeInsets.all(18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const _Heading('Battery health'),
            const SizedBox(height: 12),
            Row(children: [
              _Stat('${vehicle.batteryLevelPct}%', 'Charge'),
              _Stat('${health.healthPct}%', 'Health (demo)'),
              _Stat('${health.temperatureC} °C', 'Temp (demo)'),
            ]),
          ]),
        ),
        const SizedBox(height: 22),
        const _Heading('Alerts'),
        if (alerts.isEmpty) const _Note('No alerts for this vehicle.'),
        for (final alert in alerts)
          _AlertCard(alert: alert, swapCapable: vehicle.swapCapable, time: date.format(alert.raisedAt)),
        const SizedBox(height: 8),
        const _Note('Send a test alert (demo only, nothing is measured):'),
        Wrap(spacing: 8, children: [
          for (final grade in AlertGrade.values)
            ActionChip(
              avatar: Icon(Icons.circle, size: 12, color: _gradeColor(grade)),
              label: Text(grade.label),
              onPressed: () => store.raiseAlert(vehicle.id, grade),
            ),
        ]),
        const SizedBox(height: 22),
        const _Heading('Service tickets'),
        const _Note('Saved to your account. A service desk sees a ticket only if you send it to one.'),
        TextButton.icon(
          onPressed: () => Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => ServiceDeskScreen(vehicle: vehicle))),
          icon: const Icon(Icons.support_agent_rounded),
          label: const Text('Service desks and sharing'),
        ),
        for (final ticket in tickets)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(ticket.closed ? Icons.check_circle_rounded : Icons.build_circle_rounded,
                color: ticket.closed ? AppColors.success : AppColors.sunGlow),
            title: Text(ticket.description),
            subtitle: Text('${ticket.closed ? 'Closed' : ticket.inProgress ? 'In progress' : 'Open'}'
                '${ticket.deskId != null ? ' · with a service desk' : ''} · ${date.format(ticket.openedAt)}'
                '${ticket.deskNote != null ? '\n${ticket.deskNote}' : ''}'),
            trailing: ticket.closed
                ? null
                : TextButton(onPressed: () => store.closeTicket(ticket.id), child: const Text('Close')),
          ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () => _newTicket(vehicle.id),
          icon: const Icon(Icons.add_rounded),
          label: const Text('Raise a ticket'),
        ),
        const SizedBox(height: 22),
        const _Heading('Repair history (demo)'),
        for (final (title, detail) in demoRepairHistory)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.history_rounded),
            title: Text(title),
            subtitle: Text(detail),
          ),
        const SizedBox(height: 14),
        const _Heading('Warranty (demo)'),
        _Note('Battery warranty active, ${health.warrantyYearsLeft} years left.'),
      ],
    );
  }
}

class _AlertCard extends StatelessWidget {
  final BatteryAlert alert;
  final bool swapCapable;
  final String time;

  const _AlertCard({required this.alert, required this.swapCapable, required this.time});

  @override
  Widget build(BuildContext context) {
    final store = context.read<CareStore>();
    final color = _gradeColor(alert.grade);
    final urgent = alert.grade == AlertGrade.stopSafely;

    return Card(
      margin: const EdgeInsets.only(top: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: color, width: urgent ? 3 : 1.5),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${alert.grade.label.toUpperCase()} · test alert · $time',
              style: GoogleFonts.nunitoSans(fontSize: 11.5, fontWeight: FontWeight.w800, color: AppColors.textSecondary)),
          const SizedBox(height: 4),
          _Heading(alert.grade.title),
          Text(alert.grade.action),
          if (alert.ticketId != null) const _Note('A service ticket has been opened.'),
          Wrap(spacing: 4, children: [
            if (!alert.acknowledged)
              TextButton(onPressed: () => store.acknowledge(alert.id), child: const Text('Acknowledge')),
            if (alert.grade == AlertGrade.serviceSoon && alert.ticketId == null)
              TextButton(onPressed: () => store.openTicketForAlert(alert.id), child: const Text('Open ticket')),
            if (!urgent)
              TextButton(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const HomeShell())),
                child: const Text('Find a charger'),
              ),
            if (!urgent && swapCapable)
              TextButton(
                onPressed: () => Navigator.of(context)
                    .push(MaterialPageRoute(builder: (_) => const BatterySwapHomeScreen())),
                child: const Text('Swap battery'),
              ),
          ]),
        ]),
      ),
    );
  }
}

class _NewTicketDialog extends StatefulWidget {
  const _NewTicketDialog();

  @override
  State<_NewTicketDialog> createState() => _NewTicketDialogState();
}

class _NewTicketDialogState extends State<_NewTicketDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Raise a ticket'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLines: 3,
        decoration: const InputDecoration(hintText: 'What is wrong?'),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        TextButton(onPressed: () => Navigator.pop(context, _controller.text), child: const Text('Save')),
      ],
    );
  }
}

class _Heading extends StatelessWidget {
  final String text;
  const _Heading(this.text);

  @override
  Widget build(BuildContext context) => Text(text,
      style: GoogleFonts.baloo2(fontWeight: FontWeight.w700, fontSize: 16, color: AppColors.deepAzure));
}

class _Note extends StatelessWidget {
  final String text;
  const _Note(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Text(text, style: GoogleFonts.nunitoSans(color: AppColors.textSecondary, fontWeight: FontWeight.w600, fontSize: 12.5)),
      );
}

class _Stat extends StatelessWidget {
  final String value;
  final String label;
  const _Stat(this.value, this.label);

  @override
  Widget build(BuildContext context) => Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(value, style: GoogleFonts.baloo2(fontSize: 22, fontWeight: FontWeight.w800, color: AppColors.deepAzure)),
          Text(label, style: GoogleFonts.nunitoSans(fontSize: 12, color: AppColors.textSecondary, fontWeight: FontWeight.w700)),
        ]),
      );
}
