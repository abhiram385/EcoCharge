import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import '../../theme/app_theme.dart';
import '../../widgets/aero/aero_background.dart';
import '../../widgets/aero/glass_panel.dart';
import '../../widgets/motion/squash_switch_tile.dart';
import '../models/mfg_models.dart';
import '../providers/manufacturer_provider.dart';
import '../widgets/mfg_confirm_dialog.dart';
import '../widgets/mfg_kpi_card.dart';
import '../widgets/mfg_section_header.dart';
import '../widgets/mfg_status_badge.dart';
import 'battery_detail_screen.dart';

class RetailerDetailScreen extends StatefulWidget {
  final String retailerId;
  final ManufacturerProvider provider;

  const RetailerDetailScreen({
    super.key,
    required this.retailerId,
    required this.provider,
  });

  @override
  State<RetailerDetailScreen> createState() => _RetailerDetailScreenState();
}

class _RetailerDetailScreenState extends State<RetailerDetailScreen> {
  Future<void> _toggleStatus(Retailer r) async {
    final suspending = r.status != RetailerStatus.suspended;
    final ok = await showMfgConfirmDialog(
      context,
      title: suspending ? 'Suspend ${r.name}?' : 'Reactivate ${r.name}?',
      message: suspending
          ? 'The partner will lose selling and swapping privileges until reactivated.'
          : 'This restores active partner access for ${r.name}.',
      confirmLabel: suspending ? 'Suspend' : 'Reactivate',
      icon: suspending ? Icons.block_rounded : Icons.verified_rounded,
      destructive: suspending,
    );
    if (!ok || !mounted) return;
    await widget.provider.setRetailerStatus(
      retailerId: r.id,
      status: suspending ? RetailerStatus.suspended : RetailerStatus.active,
      reason: suspending ? 'Suspended via Manufacturer Console.' : 'Reactivated after review.',
    );
    if (mounted) setState(() {});
  }

  Future<void> _updatePerm(Retailer r, RetailerPermissions perms) async {
    await widget.provider.updateRetailerPermissions(
      retailerId: r.id,
      permissions: perms,
    );
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.provider.retailers.where((x) => x.id == widget.retailerId).firstOrNull;
    if (r == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Retailer')),
        body: const Center(child: Text('Retailer not found.')),
      );
    }
    final assignedPacks = widget.provider.batteries.where((b) => b.retailerId == r.id).take(12).toList();
    final inr = NumberFormat.compactCurrency(locale: 'en_IN', symbol: '₹', decimalDigits: 1);
    final isWide = MediaQuery.sizeOf(context).width >= 900;
    final sellThrough = r.packsAllocated == 0 ? 0.0 : (r.packsSold / r.packsAllocated) * 100;

    return Scaffold(
      appBar: AppBar(
        title: Text(r.name),
        actions: [
          TextButton.icon(
            onPressed: () => _toggleStatus(r),
            icon: Icon(
              r.status == RetailerStatus.suspended ? Icons.check_circle_rounded : Icons.block_rounded,
              color: r.status == RetailerStatus.suspended ? AppColors.leafDark : AppColors.error,
              size: 18,
            ),
            label: Text(
              r.status == RetailerStatus.suspended ? 'Reactivate' : 'Suspend',
              style: TextStyle(
                color: r.status == RetailerStatus.suspended ? AppColors.leafDark : AppColors.error,
              ),
            ),
          ),
        ],
      ),
      body: AeroBackground(
        bubbleCount: 3,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            GlassPanel(
              radius: 20,
              padding: const EdgeInsets.all(16),
              child: Wrap(
                spacing: 10,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  MfgStatusBadge.retailer(r.status),
                  Chip(label: Text('${r.city}, ${r.state}')),
                  Chip(label: Text(r.contactName)),
                  Chip(label: Text(r.phone)),
                  Chip(label: Text('Rating ★ ${r.avgRating}')),
                ],
              ),
            ),
            const SizedBox(height: 12),
            GridView.count(
              crossAxisCount: isWide ? 4 : 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: isWide ? 1.85 : 1.38,
              children: [
                MfgKpiCard(
                  label: 'Revenue (INR)',
                  value: inr.format(r.revenueInr),
                  icon: Icons.currency_rupee_rounded,
                  accent: AppColors.deepAzure,
                ),
                MfgKpiCard(
                  label: 'Sell-through',
                  value: '${sellThrough.toStringAsFixed(0)}%',
                  subtitle: '${r.packsSold} of ${r.packsAllocated} sold',
                  icon: Icons.trending_up_rounded,
                  accent: AppColors.leafDark,
                ),
                MfgKpiCard(
                  label: 'Active Fleet',
                  value: '${r.packsActive}',
                  icon: Icons.bolt_rounded,
                  accent: AppColors.skyBlue,
                ),
                MfgKpiCard(
                  label: 'Open Claims',
                  value: '${r.openClaims}',
                  icon: Icons.verified_user_rounded,
                  accent: r.openClaims > 0 ? const Color(0xFF9C5D00) : AppColors.leafDark,
                ),
              ],
            ),
            const SizedBox(height: 14),
            GlassPanel(
              radius: 20,
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const MfgSectionHeader(
                    title: 'Partner Permissions',
                    subtitle: 'Changes apply immediately and write to the audit log',
                  ),
                  const SizedBox(height: 6),
                  SquashSwitchTile(
                    value: r.permissions.canSell,
                    onChanged: (v) => _updatePerm(r, r.permissions.copyWith(canSell: v)),
                    title: const Text('Sell new battery packs', style: TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: const Text('Allow new retail activations'),
                  ),
                  SquashSwitchTile(
                    value: r.permissions.canSwap,
                    onChanged: (v) => _updatePerm(r, r.permissions.copyWith(canSwap: v)),
                    title: const Text('Operate swap cabinet', style: TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: const Text('Check packs in/out for swapping'),
                  ),
                  SquashSwitchTile(
                    value: r.permissions.canSubmitWarranty,
                    onChanged: (v) => _updatePerm(r, r.permissions.copyWith(canSubmitWarranty: v)),
                    title: const Text('Submit warranty claims', style: TextStyle(fontWeight: FontWeight.w700)),
                  ),
                  SquashSwitchTile(
                    value: r.permissions.canViewTelemetry,
                    onChanged: (v) => _updatePerm(r, r.permissions.copyWith(canViewTelemetry: v)),
                    title: const Text('View pack BMS telemetry', style: TextStyle(fontWeight: FontWeight.w700)),
                  ),
                  SquashSwitchTile(
                    value: r.permissions.canInitiateRecall,
                    onChanged: (v) => _updatePerm(r, r.permissions.copyWith(canInitiateRecall: v)),
                    title: const Text('Initiate local recall hold', style: TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: const Text('Elevated safety privilege'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            GlassPanel(
              radius: 20,
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  MfgSectionHeader(
                    title: 'Assigned Packs',
                    subtitle: 'Showing up to 12 of ${r.packsAllocated}',
                  ),
                  const SizedBox(height: 8),
                  for (final b in assignedPacks)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: Text(
                        '${b.serial} · ${b.model}',
                        style: GoogleFonts.nunitoSans(fontWeight: FontWeight.w800, color: AppColors.deepAzure),
                      ),
                      subtitle: Text('SoH ${b.sohPct}% · SoC ${b.socPct}% · ${b.batchId}'),
                      trailing: MfgStatusBadge.battery(b.status, compact: true),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => BatteryDetailScreen(serial: b.serial, provider: widget.provider),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
