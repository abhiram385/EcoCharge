import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import '../../theme/app_theme.dart';
import '../../widgets/aero/glass_panel.dart';
import '../models/mfg_models.dart';
import '../providers/manufacturer_provider.dart';
import '../widgets/mfg_fleet_map.dart';
import '../widgets/mfg_kpi_card.dart';
import '../widgets/mfg_section_header.dart';
import '../widgets/mfg_state_views.dart';
import '../widgets/mfg_status_badge.dart';
import 'battery_detail_screen.dart';

class DashboardScreen extends StatelessWidget {
  final ManufacturerProvider provider;
  final ValueChanged<int> onNavigate;

  const DashboardScreen({
    super.key,
    required this.provider,
    required this.onNavigate,
  });

  @override
  Widget build(BuildContext context) {
    final s = provider.dashboard;
    if (s == null) return const MfgLoadingView();
    final isWide = MediaQuery.sizeOf(context).width >= 960;
    final inr = NumberFormat.compactCurrency(locale: 'en_IN', symbol: '₹', decimalDigits: 1);

    final healthChart = GlassPanel(
      radius: 20,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const MfgSectionHeader(
            title: 'Health Distribution (SoH)',
            subtitle: '12 packs grouped by state of health',
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 200,
            child: _HealthBarChart(buckets: s.healthBuckets),
          ),
        ],
      ),
    );

    final faultTrendChart = GlassPanel(
      radius: 20,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const MfgSectionHeader(
            title: 'Fault Trend (6 Months)',
            subtitle: 'Critical, warning, and info telemetry events',
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 200,
            child: _FaultTrendChart(points: s.faultTrend),
          ),
          const SizedBox(height: 8),
          const Wrap(
            spacing: 14,
            children: [
              _ChartLegend(color: AppColors.error, label: 'Critical'),
              _ChartLegend(color: AppColors.sunGlow, label: 'Warning'),
              _ChartLegend(color: AppColors.skyBlue, label: 'Info'),
            ],
          ),
        ],
      ),
    );

    final alertsCard = GlassPanel(
      radius: 20,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MfgSectionHeader(
            title: 'Recent Critical Alerts',
            subtitle: '${s.openCriticalAlerts} open critical',
            trailing: TextButton(
              onPressed: () => onNavigate(2),
              child: const Text('View all'),
            ),
          ),
          const SizedBox(height: 8),
          if (s.recentCriticalAlerts.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: Text(
                  'No open critical alerts 🎉',
                  style: GoogleFonts.nunitoSans(
                    color: AppColors.leafDark,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            )
          else
            for (final a in s.recentCriticalAlerts)
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                leading: const Icon(Icons.dangerous_rounded, color: AppColors.error, size: 22),
                title: Text(
                  a.title,
                  style: GoogleFonts.nunitoSans(
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                    color: AppColors.deepAzure,
                  ),
                ),
                subtitle: Text(
                  '${a.batterySerial} · ${a.city}',
                  style: GoogleFonts.nunitoSans(fontSize: 11.5, color: AppColors.textSecondary),
                ),
                trailing: MfgStatusBadge.alertStatus(a.status, compact: true),
                onTap: () {
                  final pack = provider.batteries.where((b) => b.serial == a.batterySerial).firstOrNull;
                  if (pack != null) {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => BatteryDetailScreen(
                          serial: pack.serial,
                          provider: provider,
                        ),
                      ),
                    );
                  }
                },
              ),
        ],
      ),
    );

    final mapCard = GlassPanel(
      radius: 20,
      padding: const EdgeInsets.all(16),
      child: MfgFleetMap(
        title: 'Fleet Map',
        batteries: provider.batteries,
        height: isWide ? 310 : 250,
      ),
    );

    return RefreshIndicator(
      onRefresh: provider.loadAll,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          GridView.count(
            crossAxisCount: isWide ? 4 : 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: isWide ? 1.8 : 1.32,
            children: [
              MfgKpiCard(
                label: 'Produced',
                value: '${s.produced}',
                subtitle: 'Revenue ${inr.format(s.fleetRevenueInr)}',
                icon: Icons.precision_manufacturing_rounded,
                accent: AppColors.deepAzure,
                onTap: () => onNavigate(1),
              ),
              MfgKpiCard(
                label: 'Sold',
                value: '${s.sold}',
                subtitle: '${provider.retailers.length} retailers',
                icon: Icons.shopping_bag_rounded,
                accent: AppColors.skyBlue,
                onTap: () => onNavigate(3),
              ),
              MfgKpiCard(
                label: 'Active',
                value: '${s.active}',
                subtitle: 'Avg SoH ${s.avgSoh.toStringAsFixed(1)}%',
                icon: Icons.electric_bolt_rounded,
                accent: AppColors.leafDark,
                onTap: () => onNavigate(1),
              ),
              MfgKpiCard(
                label: 'Faulty',
                value: '${s.faulty}',
                subtitle: '${s.recalled} recalled · ${s.stolen} stolen',
                icon: Icons.error_outline_rounded,
                accent: AppColors.error,
                onTap: () => onNavigate(2),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (isWide)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: healthChart),
                const SizedBox(width: 14),
                Expanded(child: faultTrendChart),
              ],
            )
          else ...[
            healthChart,
            const SizedBox(height: 14),
            faultTrendChart,
          ],
          const SizedBox(height: 14),
          if (isWide)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 6, child: mapCard),
                const SizedBox(width: 14),
                Expanded(flex: 5, child: alertsCard),
              ],
            )
          else ...[
            alertsCard,
            const SizedBox(height: 14),
            mapCard,
          ],
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}

class _HealthBarChart extends StatelessWidget {
  final Map<String, int> buckets;
  const _HealthBarChart({required this.buckets});

  @override
  Widget build(BuildContext context) {
    final entries = buckets.entries.toList();
    final maxY = (entries.map((e) => e.value).fold<int>(0, (a, b) => a > b ? a : b) * 1.25).clamp(10, 220).toDouble();
    final colors = [AppColors.leafDark, AppColors.skyBlue, AppColors.sunGlow, AppColors.error];

    return BarChart(
      BarChartData(
        maxY: maxY,
        gridData: FlGridData(
          drawVerticalLine: false,
          getDrawingHorizontalLine: (_) => FlLine(color: AppColors.divider, strokeWidth: 1),
        ),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 32,
              getTitlesWidget: (v, _) => Text(
                v.toInt().toString(),
                style: GoogleFonts.nunitoSans(fontSize: 10.5, color: AppColors.textMuted, fontWeight: FontWeight.w700),
              ),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              getTitlesWidget: (v, _) {
                final i = v.toInt();
                if (i < 0 || i >= entries.length) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    entries[i].key,
                    style: GoogleFonts.nunitoSans(fontSize: 11, color: AppColors.deepAzure, fontWeight: FontWeight.w800),
                  ),
                );
              },
            ),
          ),
        ),
        barGroups: [
          for (var i = 0; i < entries.length; i++)
            BarChartGroupData(
              x: i,
              barRods: [
                BarChartRodData(
                  toY: entries[i].value.toDouble(),
                  color: colors[i % colors.length],
                  width: 28,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(8)),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _FaultTrendChart extends StatelessWidget {
  final List<FaultTrendPoint> points;
  const _FaultTrendChart({required this.points});

  @override
  Widget build(BuildContext context) {
    return LineChart(
      LineChartData(
        gridData: FlGridData(
          drawVerticalLine: false,
          getDrawingHorizontalLine: (_) => FlLine(color: AppColors.divider, strokeWidth: 1),
        ),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 28,
              getTitlesWidget: (v, _) => Text(
                v.toInt().toString(),
                style: GoogleFonts.nunitoSans(fontSize: 10.5, color: AppColors.textMuted, fontWeight: FontWeight.w700),
              ),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              getTitlesWidget: (v, _) {
                final i = v.toInt();
                if (i < 0 || i >= points.length) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    points[i].label,
                    style: GoogleFonts.nunitoSans(fontSize: 11, color: AppColors.deepAzure, fontWeight: FontWeight.w800),
                  ),
                );
              },
            ),
          ),
        ),
        lineBarsData: [
          _series(points.map((p) => p.critical.toDouble()).toList(), AppColors.error),
          _series(points.map((p) => p.warning.toDouble()).toList(), AppColors.sunGlow),
          _series(points.map((p) => p.info.toDouble()).toList(), AppColors.skyBlue),
        ],
      ),
    );
  }

  LineChartBarData _series(List<double> ys, Color color) => LineChartBarData(
        spots: [for (var i = 0; i < ys.length; i++) FlSpot(i.toDouble(), ys[i])],
        isCurved: true,
        color: color,
        barWidth: 2.6,
        dotData: const FlDotData(show: true),
        belowBarData: BarAreaData(show: true, color: color.withValues(alpha: 0.08)),
      );
}

class _ChartLegend extends StatelessWidget {
  final Color color;
  final String label;
  const _ChartLegend({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 10, height: 10, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 5),
        Text(
          label,
          style: GoogleFonts.nunitoSans(fontSize: 11.5, fontWeight: FontWeight.w700, color: AppColors.textSecondary),
        ),
      ],
    );
  }
}
