import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import '../../theme/app_theme.dart';
import '../../widgets/aero/glass_panel.dart';
import '../models/mfg_models.dart';
import '../providers/manufacturer_provider.dart';
import '../widgets/mfg_confirm_dialog.dart';
import '../widgets/mfg_status_badge.dart';

class FirmwareBmsScreen extends StatefulWidget {
  final ManufacturerProvider provider;
  const FirmwareBmsScreen({super.key, required this.provider});

  @override
  State<FirmwareBmsScreen> createState() => _FirmwareBmsScreenState();
}

class _FirmwareBmsScreenState extends State<FirmwareBmsScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 2, vsync: this);

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _pushRollout(FirmwareRelease fw) async {
    int stagePct = (fw.progress * 100).round().clamp(10, 100);
    if (stagePct < 25) stagePct = 25;
    final selectedPct = await showDialog<int>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
          title: Text('Staged Rollout · ${fw.version}', style: GoogleFonts.baloo2(fontWeight: FontWeight.w800)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Choose target cohort percentage (${fw.targetCount} compatible packs):',
                style: GoogleFonts.nunitoSans(fontSize: 13, color: AppColors.textSecondary, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 12),
              Text(
                '$stagePct% (~${((fw.targetCount * stagePct) / 100).round()} packs)',
                style: GoogleFonts.baloo2(fontSize: 20, fontWeight: FontWeight.w800, color: AppColors.deepAzure),
              ),
              Slider(
                value: stagePct.toDouble(),
                min: 10,
                max: 100,
                divisions: 9,
                label: '$stagePct%',
                onChanged: (v) => setLocal(() => stagePct = v.round()),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(onPressed: () => Navigator.pop(ctx, stagePct), child: const Text('Continue')),
          ],
        ),
      ),
    );
    if (selectedPct == null || !mounted) return;
    final confirmed = await showMfgConfirmDialog(
      context,
      title: 'Push ${fw.version} to $selectedPct%?',
      message: 'This initiates an over-the-air firmware rollout to compatible battery packs.',
      confirmLabel: 'Push Firmware',
      icon: Icons.system_update_rounded,
    );
    if (!confirmed || !mounted) return;
    await widget.provider.startFirmwareRollout(fw.version, selectedPct);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Firmware ${fw.version} rollout pushed to $selectedPct%.')),
      );
    }
  }

  Future<void> _editParam(BmsParameter param) async {
    double nextVal = param.value;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
          title: Text(param.label, style: GoogleFonts.baloo2(fontWeight: FontWeight.w800)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(param.description, style: GoogleFonts.nunitoSans(color: AppColors.textSecondary, fontSize: 12.5)),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Min ${param.minSafe} ${param.unit}', style: GoogleFonts.nunitoSans(fontSize: 11, fontWeight: FontWeight.w700)),
                  Text(
                    '${nextVal.toStringAsFixed(param.step < 1 ? 2 : 0)} ${param.unit}',
                    style: GoogleFonts.baloo2(fontSize: 22, fontWeight: FontWeight.w800, color: AppColors.deepAzure),
                  ),
                  Text('Max ${param.maxSafe} ${param.unit}', style: GoogleFonts.nunitoSans(fontSize: 11, fontWeight: FontWeight.w700)),
                ],
              ),
              Slider(
                value: nextVal.clamp(param.minSafe, param.maxSafe),
                min: param.minSafe,
                max: param.maxSafe,
                divisions: ((param.maxSafe - param.minSafe) / param.step).round(),
                onChanged: (v) => setLocal(() => nextVal = double.parse(v.toStringAsFixed(2))),
              ),
              if (param.isCritical)
                Text(
                  'Safety-critical limit: changes require confirmation and are audit-logged.',
                  style: GoogleFonts.nunitoSans(fontSize: 11.5, fontWeight: FontWeight.w700, color: AppColors.error),
                ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Apply Limit')),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    if (param.isCritical) {
      final confirm = await showMfgConfirmDialog(
        context,
        title: 'Update ${param.label}?',
        message: 'Change from ${param.value} to $nextVal ${param.unit} across active BMS profiles.',
        confirmLabel: 'Confirm Change',
        icon: Icons.tune_rounded,
      );
      if (!confirm || !mounted) return;
    }
    await widget.provider.updateBmsParameter(param.key, nextVal);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Updated ${param.label} to $nextVal ${param.unit}.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final dateFmt = DateFormat('d MMM yyyy');
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Container(
            decoration: BoxDecoration(
              color: AppColors.glass,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: Colors.white),
            ),
            child: TabBar(
              controller: _tabs,
              indicator: BoxDecoration(
                color: AppColors.skyBlue.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(999),
              ),
              dividerColor: Colors.transparent,
              labelColor: AppColors.deepAzure,
              unselectedLabelColor: AppColors.textSecondary,
              labelStyle: GoogleFonts.nunitoSans(fontWeight: FontWeight.w800),
              tabs: const [
                Tab(text: 'Firmware Rollouts'),
                Tab(text: 'BMS Safe Limits'),
              ],
            ),
          ),
        ),
        Expanded(
          child: TabBarView(
            controller: _tabs,
            children: [
              ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                itemCount: widget.provider.firmware.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (context, i) {
                  final fw = widget.provider.firmware[i];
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
                            Text(
                              fw.version,
                              style: GoogleFonts.baloo2(
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                                color: AppColors.deepAzure,
                              ),
                            ),
                            MfgStatusBadge.rollout(fw.status, compact: true),
                            if (fw.isMandatory)
                              const MfgStatusBadge(
                                label: 'Mandatory',
                                icon: Icons.priority_high_rounded,
                                color: Color(0xFFB42318),
                                background: Color(0xFFFFEAE6),
                                compact: true,
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(fw.notes, style: GoogleFonts.nunitoSans(fontSize: 12.5, color: AppColors.textSecondary)),
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: LinearProgressIndicator(
                            value: fw.progress,
                            minHeight: 8,
                            backgroundColor: AppColors.surfaceMuted,
                            valueColor: AlwaysStoppedAnimation(
                              fw.status == RolloutStatus.completed ? AppColors.leafDark : AppColors.skyBlue,
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '${fw.rolledOutCount}/${fw.targetCount} packs (${(fw.progress * 100).round()}%) · '
                          '${fw.failedCount} failed · Released ${dateFmt.format(fw.releaseDate)} · '
                          '${fw.compatibleChemistries.map((c) => c.label).join('/')}',
                          style: GoogleFonts.nunitoSans(fontSize: 11.5, fontWeight: FontWeight.w700, color: AppColors.textMuted),
                        ),
                        if (fw.status != RolloutStatus.completed) ...[
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            children: [
                              ElevatedButton.icon(
                                onPressed: () => _pushRollout(fw),
                                icon: const Icon(Icons.rocket_launch_rounded, size: 16),
                                label: const Text('Staged Push'),
                                style: ElevatedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                ),
                              ),
                              OutlinedButton.icon(
                                onPressed: () => widget.provider.advanceFirmwareRollout(fw.version),
                                icon: const Icon(Icons.fast_forward_rounded, size: 16),
                                label: const Text('+20%'),
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                ),
                              ),
                              if (fw.status == RolloutStatus.rollingOut)
                                OutlinedButton.icon(
                                  onPressed: () async {
                                    final ok = await showMfgConfirmDialog(
                                      context,
                                      title: 'Pause ${fw.version} rollout?',
                                      message: 'No additional packs will receive ${fw.version} until resumed.',
                                      confirmLabel: 'Pause Rollout',
                                      icon: Icons.pause_circle_rounded,
                                    );
                                    if (ok && mounted) await widget.provider.pauseFirmwareRollout(fw.version);
                                  },
                                  icon: const Icon(Icons.pause_rounded, size: 16),
                                  label: const Text('Pause'),
                                  style: OutlinedButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  );
                },
              ),
              ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                itemCount: widget.provider.bmsParams.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (context, i) {
                  final p = widget.provider.bmsParams[i];
                  return GlassPanel(
                    radius: 18,
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: 8,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    p.label,
                                    style: GoogleFonts.baloo2(
                                      fontSize: 15.5,
                                      fontWeight: FontWeight.w800,
                                      color: AppColors.deepAzure,
                                    ),
                                  ),
                                  if (p.isCritical)
                                    const MfgStatusBadge(
                                      label: 'Safety Limit',
                                      icon: Icons.shield_rounded,
                                      color: Color(0xFFB42318),
                                      background: Color(0xFFFFEAE6),
                                      compact: true,
                                    ),
                                ],
                              ),
                              Text(p.description, style: GoogleFonts.nunitoSans(fontSize: 12, color: AppColors.textSecondary)),
                              const SizedBox(height: 4),
                              Text(
                                'Safe range: ${p.minSafe}–${p.maxSafe} ${p.unit} (default ${p.defaultValue})',
                                style: GoogleFonts.nunitoSans(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.textMuted),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              '${p.value} ${p.unit}',
                              style: GoogleFonts.baloo2(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: AppColors.deepAzure,
                              ),
                            ),
                            TextButton(
                              onPressed: () => _editParam(p),
                              child: const Text('Edit'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ],
    );
  }
}
