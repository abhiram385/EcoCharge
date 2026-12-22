import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import '../../theme/app_theme.dart';
import '../../widgets/aero/glass_panel.dart';
import '../models/mfg_models.dart';
import '../providers/manufacturer_provider.dart';
import '../widgets/mfg_confirm_dialog.dart';
import '../widgets/mfg_fleet_map.dart';
import '../widgets/mfg_state_views.dart';
import '../widgets/mfg_status_badge.dart';

class RecoveryModeScreen extends StatefulWidget {
  final ManufacturerProvider provider;
  const RecoveryModeScreen({super.key, required this.provider});

  @override
  State<RecoveryModeScreen> createState() => _RecoveryModeScreenState();
}

class _RecoveryModeScreenState extends State<RecoveryModeScreen> {
  Future<void> _flagPackDialog() async {
    final candidates = widget.provider.batteries
        .where((b) => !b.recoveryFlagged && b.status != BatteryStatus.recycled)
        .toList();
    if (candidates.isEmpty) return;
    String serial = candidates.first.serial;
    final firCtrl = TextEditingController(text: 'FIR/2026/');
    final noteCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
          title: Text('Flag Stolen Pack', style: GoogleFonts.baloo2(fontWeight: FontWeight.w800, color: AppColors.deepAzure)),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: serial,
                  decoration: const InputDecoration(labelText: 'Battery Serial'),
                  items: [
                    for (final b in candidates.take(40))
                      DropdownMenuItem(value: b.serial, child: Text('${b.serial} (${b.city})')),
                  ],
                  onChanged: (v) => setLocal(() => serial = v ?? serial),
                ),
                const SizedBox(height: 10),
                TextField(controller: firCtrl, decoration: const InputDecoration(labelText: 'Police / FIR Reference')),
                const SizedBox(height: 10),
                TextField(
                  controller: noteCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'Incident note'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.error, foregroundColor: Colors.white),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Continue'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final confirmed = await showMfgConfirmDialog(
      context,
      title: 'Activate Recovery Mode for $serial?',
      message: 'This marks the pack as stolen, enables high-frequency tracking, and logs an audit entry.',
      confirmLabel: 'Activate Recovery',
      icon: Icons.gpp_bad_rounded,
    );
    if (!confirmed || !mounted) return;
    await widget.provider.flagBatteryStolen(
      serial: serial,
      policeRef: firCtrl.text,
      note: noteCtrl.text.trim().isEmpty ? 'Flagged stolen via Recovery Console.' : noteCtrl.text.trim(),
    );
  }

  Future<void> _toggleImmobilize(RecoveryIncident inc) async {
    final enabling = !inc.immobilizeEnabled;
    final ok = await showMfgConfirmDialog(
      context,
      title: enabling ? 'Immobilize ${inc.batterySerial}?' : 'Release Immobilize?',
      message: enabling
          ? 'Locks charge/discharge MOSFETs on next BMS handshake. Do not engage while in traffic.'
          : 'Restores normal discharge capability for ${inc.batterySerial}.',
      confirmLabel: enabling ? 'Engage Immobilize' : 'Release Lock',
      icon: enabling ? Icons.lock_rounded : Icons.lock_open_rounded,
      destructive: enabling,
    );
    if (!ok || !mounted) return;
    await widget.provider.updateRecoveryIncident(
      incidentId: inc.id,
      status: enabling ? RecoveryStatus.immobilized : RecoveryStatus.tracking,
      immobilizeEnabled: enabling,
    );
  }

  @override
  Widget build(BuildContext context) {
    final incidents = widget.provider.incidents;
    final trackedPacks = widget.provider.batteries.where((b) => b.recoveryFlagged).toList();
    final dateFmt = DateFormat('d MMM, h:mm a');

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '${incidents.length} Active Recovery Incident${incidents.length == 1 ? '' : 's'}',
                style: GoogleFonts.baloo2(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.deepAzure),
              ),
            ),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.error,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              ),
              onPressed: _flagPackDialog,
              icon: const Icon(Icons.flag_rounded, size: 18),
              label: const Text('Flag Stolen'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (trackedPacks.isNotEmpty) ...[
          GlassPanel(
            radius: 20,
            padding: const EdgeInsets.all(14),
            child: MfgFleetMap(
              title: 'Tracked Stolen Packs',
              batteries: trackedPacks,
              height: 220,
            ),
          ),
          const SizedBox(height: 14),
        ],
        if (incidents.isEmpty)
          const MfgEmptyView(
            icon: Icons.verified_user_rounded,
            title: 'No stolen packs',
            message: 'All packs are accounted for. Use Flag Stolen to open an incident.',
          )
        else
          for (final inc in incidents) ...[
            GlassPanel(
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
                      Text(
                        '${inc.id} · ${inc.batterySerial}',
                        style: GoogleFonts.baloo2(fontSize: 16.5, fontWeight: FontWeight.w800, color: AppColors.deepAzure),
                      ),
                      MfgStatusBadge.recovery(inc.status, compact: true),
                      if (inc.immobilizeEnabled)
                        const MfgStatusBadge(
                          label: 'Immobilized',
                          icon: Icons.lock_rounded,
                          color: Color(0xFF6A1B9A),
                          background: Color(0xFFF3E5F5),
                          compact: true,
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Owner: ${inc.ownerName} · ${inc.city} · Ref: ${inc.policeRef}',
                    style: GoogleFonts.nunitoSans(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.textSecondary),
                  ),
                  Text(
                    'Last ping: ${dateFmt.format(inc.lastPingAt)} (${inc.lat.toStringAsFixed(3)}, ${inc.lng.toStringAsFixed(3)})',
                    style: GoogleFonts.nunitoSans(fontSize: 11.5, color: AppColors.textMuted),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (inc.status != RecoveryStatus.recovered && inc.status != RecoveryStatus.closed) ...[
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: inc.immobilizeEnabled ? AppColors.skyBlue : const Color(0xFF6A1B9A),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          ),
                          onPressed: () => _toggleImmobilize(inc),
                          icon: Icon(inc.immobilizeEnabled ? Icons.lock_open_rounded : Icons.lock_rounded, size: 16),
                          label: Text(inc.immobilizeEnabled ? 'Release Lock' : 'Immobilize'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => widget.provider.updateRecoveryIncident(
                            incidentId: inc.id,
                            status: RecoveryStatus.recovered,
                            immobilizeEnabled: false,
                            note: 'Pack physically recovered and verified.',
                          ),
                          icon: const Icon(Icons.check_circle_rounded, size: 16),
                          label: const Text('Mark Recovered'),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Incident Timeline',
                    style: GoogleFonts.nunitoSans(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.deepAzure),
                  ),
                  const SizedBox(height: 6),
                  for (final ev in inc.timeline)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Padding(
                            padding: EdgeInsets.only(top: 4),
                            child: Icon(Icons.circle, size: 8, color: AppColors.skyBlue),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${ev.title} — ${ev.detail} (${ev.actor}, ${dateFmt.format(ev.timestamp)})',
                              style: GoogleFonts.nunitoSans(fontSize: 11.5, color: AppColors.textSecondary),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 10),
          ],
      ],
    );
  }
}
