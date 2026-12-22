import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import '../../theme/app_theme.dart';
import '../../widgets/aero/glass_panel.dart';
import '../models/mfg_models.dart';
import '../providers/manufacturer_provider.dart';
import '../widgets/mfg_state_views.dart';
import '../widgets/mfg_status_badge.dart';
import 'battery_detail_screen.dart';

class AlertsScreen extends StatefulWidget {
  final ManufacturerProvider provider;
  const AlertsScreen({super.key, required this.provider});

  @override
  State<AlertsScreen> createState() => _AlertsScreenState();
}

class _AlertsScreenState extends State<AlertsScreen> {
  AlertSeverity? _severity;
  AlertStatus? _status;

  static const _engineers = ['Rohan Kulkarni', 'Ananya Deshmukh', 'Vikram Rao', 'Meera Nair'];

  Future<void> _assign(BatteryAlert alert) async {
    String selected = alert.assignedTo ?? _engineers.first;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Text('Assign ${alert.id}', style: GoogleFonts.baloo2(fontWeight: FontWeight.w800)),
          content: DropdownButtonFormField<String>(
            initialValue: selected,
            decoration: const InputDecoration(labelText: 'Technician / Owner'),
            items: [for (final e in _engineers) DropdownMenuItem(value: e, child: Text(e))],
            onChanged: (v) => setLocal(() => selected = v ?? selected),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Assign')),
          ],
        ),
      ),
    );
    if (ok == true && mounted) {
      await widget.provider.updateAlertStatus(
        alertId: alert.id,
        status: AlertStatus.assigned,
        assignedTo: selected,
      );
    }
  }

  Future<void> _resolve(BatteryAlert alert) async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text('Resolve ${alert.id}', style: GoogleFonts.baloo2(fontWeight: FontWeight.w800)),
        content: TextField(
          controller: ctrl,
          maxLines: 3,
          decoration: const InputDecoration(labelText: 'Resolution note', hintText: 'Describe action taken...'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Resolve')),
        ],
      ),
    );
    if (ok == true && mounted) {
      await widget.provider.updateAlertStatus(
        alertId: alert.id,
        status: AlertStatus.resolved,
        resolutionNote: ctrl.text.trim().isEmpty ? 'Resolved by operations console.' : ctrl.text.trim(),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final filtered = widget.provider.alerts.where((a) {
      if (_severity != null && a.severity != _severity) return false;
      if (_status != null && a.status != _status) return false;
      return true;
    }).toList();
    final dateFmt = DateFormat('d MMM, h:mm a');

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                FilterChip(
                  label: const Text('All'),
                  selected: _severity == null && _status == null,
                  onSelected: (_) => setState(() {
                    _severity = null;
                    _status = null;
                  }),
                ),
                const SizedBox(width: 8),
                for (final sev in AlertSeverity.values) ...[
                  FilterChip(
                    label: Text(sev.label),
                    selected: _severity == sev,
                    onSelected: (_) => setState(() => _severity = _severity == sev ? null : sev),
                  ),
                  const SizedBox(width: 8),
                ],
                for (final st in AlertStatus.values) ...[
                  FilterChip(
                    label: Text(st.label),
                    selected: _status == st,
                    onSelected: (_) => setState(() => _status = _status == st ? null : st),
                  ),
                  const SizedBox(width: 8),
                ],
              ],
            ),
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? MfgEmptyView(
                  icon: Icons.notifications_off_rounded,
                  title: 'No alerts match filters',
                  message: 'Reset filters to see all fleet alerts.',
                  actionLabel: 'Show all',
                  onAction: () => setState(() {
                    _severity = null;
                    _status = null;
                  }),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                  itemCount: filtered.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (context, i) {
                    final a = filtered[i];
                    return GlassPanel(
                      radius: 18,
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              MfgStatusBadge.severity(a.severity, compact: true),
                              MfgStatusBadge.alertStatus(a.status, compact: true),
                              Text(
                                '${a.id} · ${a.city}',
                                style: GoogleFonts.nunitoSans(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.textMuted,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            a.title,
                            style: GoogleFonts.baloo2(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: AppColors.deepAzure,
                            ),
                          ),
                          Text(
                            a.message,
                            style: GoogleFonts.nunitoSans(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Pack: ${a.batterySerial} · ${dateFmt.format(a.createdAt)}'
                            '${a.assignedTo != null ? ' · Assigned: ${a.assignedTo}' : ''}',
                            style: GoogleFonts.nunitoSans(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textMuted,
                            ),
                          ),
                          if (a.resolutionNote != null) ...[
                            const SizedBox(height: 4),
                            Text(
                              'Resolution: ${a.resolutionNote}',
                              style: GoogleFonts.nunitoSans(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: AppColors.leafDark,
                              ),
                            ),
                          ],
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              OutlinedButton.icon(
                                onPressed: () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => BatteryDetailScreen(
                                      serial: a.batterySerial,
                                      provider: widget.provider,
                                    ),
                                  ),
                                ),
                                icon: const Icon(Icons.battery_std_rounded, size: 16),
                                label: const Text('Inspect'),
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                ),
                              ),
                              if (a.status == AlertStatus.open)
                                OutlinedButton.icon(
                                  onPressed: () => widget.provider.updateAlertStatus(
                                    alertId: a.id,
                                    status: AlertStatus.acknowledged,
                                  ),
                                  icon: const Icon(Icons.visibility_rounded, size: 16),
                                  label: const Text('Acknowledge'),
                                  style: OutlinedButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                  ),
                                ),
                              if (a.status != AlertStatus.resolved) ...[
                                OutlinedButton.icon(
                                  onPressed: () => _assign(a),
                                  icon: const Icon(Icons.assignment_ind_rounded, size: 16),
                                  label: const Text('Assign'),
                                  style: OutlinedButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                  ),
                                ),
                                ElevatedButton.icon(
                                  onPressed: () => _resolve(a),
                                  icon: const Icon(Icons.check_rounded, size: 16),
                                  label: const Text('Resolve'),
                                  style: ElevatedButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
