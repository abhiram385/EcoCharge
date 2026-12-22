import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import '../../theme/app_theme.dart';
import '../../widgets/aero/glass_panel.dart';
import '../../widgets/motion/squash_switch_tile.dart';
import '../models/mfg_models.dart';
import '../../services/logout.dart';
import '../providers/manufacturer_provider.dart';
import '../widgets/mfg_confirm_dialog.dart';
import '../widgets/mfg_section_header.dart';
import '../widgets/mfg_status_badge.dart';

class AuditSettingsScreen extends StatefulWidget {
  final ManufacturerProvider provider;
  const AuditSettingsScreen({super.key, required this.provider});

  @override
  State<AuditSettingsScreen> createState() => _AuditSettingsScreenState();
}

class _AuditSettingsScreenState extends State<AuditSettingsScreen> {
  final _searchCtrl = TextEditingController();
  AuditCategory? _category;
  bool _onlyDestructive = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mfg = widget.provider;
    final acct = mfg.currentAccount;
    final dateFmt = DateFormat('d MMM, h:mm a');
    final q = _searchCtrl.text.trim().toLowerCase();

    final entries = mfg.auditLog.where((e) {
      if (_category != null && e.category != _category) return false;
      if (_onlyDestructive && !e.destructive) return false;
      if (q.isNotEmpty) {
        final hay = '${e.actor} ${e.action} ${e.target} ${e.details}'.toLowerCase();
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        GlassPanel(
          radius: 20,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const MfgSectionHeader(title: 'Account & Demo Settings'),
              const SizedBox(height: 8),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Container(
                  width: 44,
                  height: 44,
                  decoration: const BoxDecoration(shape: BoxShape.circle, gradient: AppColors.orbGradient),
                  child: const Icon(Icons.precision_manufacturing_rounded, color: Colors.white),
                ),
                title: Text(
                  acct?.displayName ?? 'Demo Manufacturer Admin',
                  style: GoogleFonts.baloo2(fontSize: 17, fontWeight: FontWeight.w800, color: AppColors.deepAzure),
                ),
                subtitle: Text(
                  '${acct?.title ?? 'Operations'} · ${acct?.orgName ?? 'EcoCharge Mfg'}\n${acct?.email ?? 'demo@ecocharge.in'}',
                ),
                isThreeLine: true,
              ),
              const Divider(),
              SquashSwitchTile(
                value: mfg.simulateError,
                onChanged: (v) => mfg.simulateError = v,
                title: const Text('Simulate API error on next refresh', style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: const Text('Use to test error & retry states'),
              ),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Simulated latency: ${mfg.simulatedLatencyMs} ms',
                      style: GoogleFonts.nunitoSans(fontWeight: FontWeight.w700, color: AppColors.deepAzure),
                    ),
                  ),
                  Slider(
                    value: mfg.simulatedLatencyMs.toDouble(),
                    min: 0,
                    max: 1500,
                    divisions: 6,
                    onChanged: (v) => setState(() => mfg.simulatedLatencyMs = v.round()),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: () async {
                      final ok = await showMfgConfirmDialog(
                        context,
                        title: 'Reset Demo Data?',
                        message: 'Restores all 12 batteries, 10 retailers, claims, alerts, and audit logs to initial seeded state.',
                        confirmLabel: 'Reset Data',
                        icon: Icons.restart_alt_rounded,
                      );
                      if (ok && mounted) {
                        await mfg.resetDemoData();
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Demo dataset reset.')),
                          );
                        }
                      }
                    },
                    icon: const Icon(Icons.restart_alt_rounded, size: 17),
                    label: const Text('Reset Demo Data'),
                  ),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(backgroundColor: AppColors.error, foregroundColor: Colors.white),
                    onPressed: () {
                      confirmAndLogout(context);
                    },
                    icon: const Icon(Icons.logout_rounded, size: 17),
                    label: const Text('Log out'),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        GlassPanel(
          radius: 20,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              MfgSectionHeader(
                title: 'Audit Log',
                subtitle: '${entries.length} of ${mfg.auditLog.length} events',
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _searchCtrl,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  hintText: 'Search actor, action, target...',
                  prefixIcon: Icon(Icons.search_rounded),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    FilterChip(
                      label: const Text('Destructive only'),
                      selected: _onlyDestructive,
                      onSelected: (v) => setState(() => _onlyDestructive = v),
                    ),
                    const SizedBox(width: 8),
                    for (final c in AuditCategory.values) ...[
                      FilterChip(
                        label: Text(c.label),
                        selected: _category == c,
                        onSelected: (_) => setState(() => _category = _category == c ? null : c),
                      ),
                      const SizedBox(width: 8),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 10),
              for (final e in entries) ...[
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: e.destructive ? const Color(0xFFFFF5F3) : AppColors.surfaceMuted,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: e.destructive
                          ? AppColors.error.withValues(alpha: 0.3)
                          : AppColors.divider,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            e.action,
                            style: GoogleFonts.nunitoSans(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: e.destructive ? const Color(0xFFB42318) : AppColors.deepAzure,
                            ),
                          ),
                          MfgStatusBadge(
                            label: e.category.label,
                            icon: e.destructive ? Icons.warning_amber_rounded : Icons.history_edu_rounded,
                            color: e.destructive ? const Color(0xFFB42318) : AppColors.deepAzure,
                            compact: true,
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${e.target} — ${e.details}',
                        style: GoogleFonts.nunitoSans(fontSize: 12, color: AppColors.textPrimary),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${e.actor} · ${dateFmt.format(e.timestamp)} · ${e.id}',
                        style: GoogleFonts.nunitoSans(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.textMuted),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
