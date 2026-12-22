import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import '../../theme/app_theme.dart';
import '../../widgets/aero/aero_background.dart';
import '../../widgets/aero/glass_panel.dart';
import '../models/mfg_models.dart';
import '../providers/manufacturer_provider.dart';
import '../widgets/mfg_confirm_dialog.dart';
import '../widgets/mfg_fleet_map.dart';
import '../widgets/mfg_kpi_card.dart';
import '../widgets/mfg_section_header.dart';
import '../widgets/mfg_status_badge.dart';

class BatteryDetailScreen extends StatefulWidget {
  final String serial;
  final ManufacturerProvider provider;

  const BatteryDetailScreen({
    super.key,
    required this.serial,
    required this.provider,
  });

  @override
  State<BatteryDetailScreen> createState() => _BatteryDetailScreenState();
}

class _BatteryDetailScreenState extends State<BatteryDetailScreen> {
  Future<void> _flagRecovery(BatteryPack pack) async {
    final ok = await showMfgConfirmDialog(
      context,
      title: 'Flag Pack for Recovery?',
      message: 'This marks ${pack.serial} as stolen, increases telemetry frequency, and opens a recovery incident.',
      confirmLabel: 'Flag Stolen',
      icon: Icons.gpp_bad_rounded,
    );
    if (!ok || !mounted) return;
    await widget.provider.flagBatteryStolen(
      serial: pack.serial,
      policeRef: 'FIR/AUTO/${DateTime.now().year}',
      note: 'Flagged directly from Battery Detail screen.',
    );
    if (mounted) {
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${pack.serial} flagged in Recovery Mode.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final pack = widget.provider.batteries.where((b) => b.serial == widget.serial).firstOrNull;
    if (pack == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Battery Detail')),
        body: const Center(child: Text('Battery pack not found.')),
      );
    }

    final dateFmt = DateFormat('d MMM yyyy');
    final inr = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);
    final isWide = MediaQuery.sizeOf(context).width >= 900;

    return Scaffold(
      appBar: AppBar(
        title: Text(pack.serial),
        actions: [
          if (!pack.recoveryFlagged && pack.status != BatteryStatus.recycled)
            TextButton.icon(
              onPressed: () => _flagRecovery(pack),
              icon: const Icon(Icons.gpp_bad_rounded, color: AppColors.error, size: 18),
              label: const Text('Flag Stolen', style: TextStyle(color: AppColors.error)),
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
                  MfgStatusBadge.battery(pack.status),
                  Chip(label: Text('${pack.model} · ${pack.chemistry.label}')),
                  Chip(label: Text('Batch ${pack.batchId}')),
                  Chip(label: Text('FW ${pack.firmwareVersion}')),
                  Chip(label: Text(inr.format(pack.priceInr))),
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
                  label: 'State of Charge',
                  value: '${pack.socPct}%',
                  subtitle: 'Current ${pack.currentA} A',
                  icon: Icons.battery_charging_full_rounded,
                  accent: AppColors.skyBlue,
                ),
                MfgKpiCard(
                  label: 'State of Health',
                  value: '${pack.sohPct}%',
                  subtitle: '${pack.chargeCycles} charge cycles',
                  icon: Icons.favorite_rounded,
                  accent: pack.sohPct >= 80 ? AppColors.leafDark : AppColors.error,
                ),
                MfgKpiCard(
                  label: 'Temperature',
                  value: '${pack.avgTempC}°C',
                  subtitle: 'Peak ${pack.maxTempC}°C',
                  icon: Icons.thermostat_rounded,
                  accent: pack.maxTempC > 45 ? AppColors.error : const Color(0xFF9C5D00),
                ),
                MfgKpiCard(
                  label: 'Warranty',
                  value: pack.warrantyActive ? 'Active' : 'Expired',
                  subtitle: 'Until ${dateFmt.format(pack.warrantyExpiry)}',
                  icon: Icons.verified_user_rounded,
                  accent: pack.warrantyActive ? AppColors.leafDark : AppColors.textMuted,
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
                    title: '16-Cell Voltage Profile',
                    subtitle: 'Red bars indicate unbalanced drift',
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    height: 190,
                    child: BarChart(
                      BarChartData(
                        minY: 2.0,
                        maxY: 4.3,
                        gridData: FlGridData(drawVerticalLine: false),
                        borderData: FlBorderData(show: false),
                        titlesData: FlTitlesData(
                          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                          leftTitles: AxisTitles(
                            sideTitles: SideTitles(
                              showTitles: true,
                              reservedSize: 36,
                              getTitlesWidget: (v, _) => Text(
                                '${v.toStringAsFixed(1)}V',
                                style: GoogleFonts.nunitoSans(fontSize: 10, color: AppColors.textMuted),
                              ),
                            ),
                          ),
                          bottomTitles: AxisTitles(
                            sideTitles: SideTitles(
                              showTitles: true,
                              getTitlesWidget: (v, _) => Text(
                                '${v.toInt()}',
                                style: GoogleFonts.nunitoSans(fontSize: 9.5, color: AppColors.deepAzure),
                              ),
                            ),
                          ),
                        ),
                        barGroups: [
                          for (final c in pack.cells)
                            BarChartGroupData(
                              x: c.index,
                              barRods: [
                                BarChartRodData(
                                  toY: c.voltageV,
                                  color: c.balanced ? AppColors.leafGreen : AppColors.error,
                                  width: 10,
                                  borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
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
                  const MfgSectionHeader(title: 'Ownership & Retailer'),
                  const SizedBox(height: 8),
                  _InfoRow('Owner', pack.ownerName ?? 'Not yet assigned'),
                  _InfoRow('Phone', pack.ownerPhone ?? '—'),
                  _InfoRow('Retailer', pack.retailerName),
                  _InfoRow('City', pack.city),
                  _InfoRow('Manufactured', dateFmt.format(pack.manufacturedAt)),
                ],
              ),
            ),
            const SizedBox(height: 14),
            GlassPanel(
              radius: 20,
              padding: const EdgeInsets.all(16),
              child: MfgFleetMap(
                title: 'Last Known Location',
                batteries: [pack],
                height: 220,
              ),
            ),
            const SizedBox(height: 14),
            GlassPanel(
              radius: 20,
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const MfgSectionHeader(title: 'Fault History'),
                  const SizedBox(height: 8),
                  if (pack.faults.isEmpty)
                    Text(
                      'No recorded BMS faults for this pack.',
                      style: GoogleFonts.nunitoSans(color: AppColors.textSecondary, fontWeight: FontWeight.w600),
                    )
                  else
                    for (final f in pack.faults)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          f.resolved ? Icons.check_circle_rounded : Icons.warning_rounded,
                          color: f.resolved ? AppColors.leafDark : AppColors.error,
                        ),
                        title: Text(
                          '${f.code} · ${f.title}',
                          style: GoogleFonts.nunitoSans(fontWeight: FontWeight.w800, fontSize: 13),
                        ),
                        subtitle: Text(
                          '${f.note} (${dateFmt.format(f.timestamp)})',
                          style: GoogleFonts.nunitoSans(fontSize: 11.5, color: AppColors.textSecondary),
                        ),
                        trailing: MfgStatusBadge.severity(f.severity, compact: true),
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
                  const MfgSectionHeader(
                    title: 'Lifecycle Timeline',
                    subtitle: 'Production to recycling traceability',
                  ),
                  const SizedBox(height: 10),
                  for (final ev in pack.lifecycle)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: AppColors.surfaceMuted,
                              shape: BoxShape.circle,
                              border: Border.all(color: AppColors.skyBlue.withValues(alpha: 0.4)),
                            ),
                            child: Icon(ev.stage.icon, size: 17, color: AppColors.deepAzure),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${ev.stage.label} — ${ev.title}',
                                  style: GoogleFonts.nunitoSans(
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.deepAzure,
                                    fontSize: 13,
                                  ),
                                ),
                                Text(
                                  ev.detail,
                                  style: GoogleFonts.nunitoSans(
                                    fontSize: 12,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                                Text(
                                  '${dateFmt.format(ev.timestamp)} · ${ev.actor} · ${ev.location}',
                                  style: GoogleFonts.nunitoSans(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.textMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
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

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;
  const _InfoRow(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 110,
            child: Text(
              label,
              style: GoogleFonts.nunitoSans(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: AppColors.textMuted,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: GoogleFonts.nunitoSans(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: AppColors.deepAzure,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
