import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import '../../theme/app_theme.dart';
import '../../widgets/aero/glass_panel.dart';
import '../models/mfg_models.dart';
import '../providers/manufacturer_provider.dart';
import '../widgets/mfg_confirm_dialog.dart';
import '../widgets/mfg_section_header.dart';
import '../widgets/mfg_status_badge.dart';

class AnalyticsRecallsScreen extends StatefulWidget {
  final ManufacturerProvider provider;
  const AnalyticsRecallsScreen({super.key, required this.provider});

  @override
  State<AnalyticsRecallsScreen> createState() => _AnalyticsRecallsScreenState();
}

class _AnalyticsRecallsScreenState extends State<AnalyticsRecallsScreen> {
  Future<void> _exportCsv() async {
    final csv = await widget.provider.exportFleetCsv();
    await Clipboard.setData(ClipboardData(text: csv));
    if (!mounted) return;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: Text('CSV Ready (Copied)', style: GoogleFonts.baloo2(fontWeight: FontWeight.w800)),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Text(
              csv.split('\n').take(12).join('\n'),
              style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
        ],
      ),
    );
  }

  Future<void> _createRecall() async {
    final batches = widget.provider.batchStats.map((b) => b.batchId).toList();
    if (batches.isEmpty) return;
    String batchId = batches.first;
    AlertSeverity severity = AlertSeverity.critical;
    final titleCtrl = TextEditingController();
    final reasonCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
          title: Text('Create Recall Campaign', style: GoogleFonts.baloo2(fontWeight: FontWeight.w800)),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: titleCtrl, decoration: const InputDecoration(labelText: 'Campaign title')),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: batchId,
                  decoration: const InputDecoration(labelText: 'Affected Batch'),
                  items: [for (final b in batches) DropdownMenuItem(value: b, child: Text(b))],
                  onChanged: (v) => setLocal(() => batchId = v ?? batchId),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<AlertSeverity>(
                  initialValue: severity,
                  decoration: const InputDecoration(labelText: 'Severity'),
                  items: [for (final s in AlertSeverity.values) DropdownMenuItem(value: s, child: Text(s.label))],
                  onChanged: (v) => setLocal(() => severity = v ?? severity),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: reasonCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'Reason'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.error, foregroundColor: Colors.white),
              onPressed: () {
                if (titleCtrl.text.trim().isEmpty || reasonCtrl.text.trim().isEmpty) return;
                Navigator.pop(ctx, true);
              },
              child: const Text('Continue'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final confirmed = await showMfgConfirmDialog(
      context,
      title: 'Launch Recall for $batchId?',
      message: 'All active packs in batch $batchId will be flagged as Recalled and retailers notified.',
      confirmLabel: 'Launch Recall',
      icon: Icons.campaign_rounded,
    );
    if (!confirmed || !mounted) return;
    await widget.provider.createRecall(
      title: titleCtrl.text,
      batchId: batchId,
      reason: reasonCtrl.text,
      severity: severity,
    );
  }

  @override
  Widget build(BuildContext context) {
    final stats = widget.provider.batchStats;
    final recalls = widget.provider.recalls;
    final dateFmt = DateFormat('d MMM yyyy');
    final maxRate = (stats.map((s) => s.failureRatePct).fold<double>(0, (a, b) => a > b ? a : b) * 1.25).clamp(10, 100);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        GlassPanel(
          radius: 20,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              MfgSectionHeader(
                title: 'Failure Rate by Batch (%)',
                subtitle: 'Faulty + recalled units per production batch',
                trailing: OutlinedButton.icon(
                  onPressed: _exportCsv,
                  icon: const Icon(Icons.download_rounded, size: 17),
                  label: const Text('Export CSV'),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                height: 220,
                child: BarChart(
                  BarChartData(
                    maxY: maxRate.toDouble(),
                    gridData: const FlGridData(drawVerticalLine: false),
                    borderData: FlBorderData(show: false),
                    titlesData: FlTitlesData(
                      topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                      rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                      leftTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: 34,
                          getTitlesWidget: (v, _) => Text(
                            '${v.toInt()}%',
                            style: GoogleFonts.nunitoSans(fontSize: 10, color: AppColors.textMuted),
                          ),
                        ),
                      ),
                      bottomTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          getTitlesWidget: (v, _) {
                            final i = v.toInt();
                            if (i < 0 || i >= stats.length) return const SizedBox.shrink();
                            return Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text(
                                stats[i].batchId.replaceFirst('EC-', ''),
                                style: GoogleFonts.nunitoSans(fontSize: 9.5, fontWeight: FontWeight.w800, color: AppColors.deepAzure),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    barGroups: [
                      for (var i = 0; i < stats.length; i++)
                        BarChartGroupData(
                          x: i,
                          barRods: [
                            BarChartRodData(
                              toY: stats[i].failureRatePct,
                              color: stats[i].failureRatePct >= 15
                                  ? AppColors.error
                                  : (stats[i].failureRatePct >= 8 ? AppColors.sunGlow : AppColors.skyBlue),
                              width: 18,
                              borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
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
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: Text(
                'Recall Campaigns (${recalls.length})',
                style: GoogleFonts.baloo2(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.deepAzure),
              ),
            ),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.error,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              ),
              onPressed: _createRecall,
              icon: const Icon(Icons.campaign_rounded, size: 18),
              label: const Text('New Recall'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        for (final r in recalls) ...[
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
                    Text(r.id, style: GoogleFonts.baloo2(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.deepAzure)),
                    MfgStatusBadge.recall(r.status, compact: true),
                    MfgStatusBadge.severity(r.severity, compact: true),
                  ],
                ),
                const SizedBox(height: 4),
                Text(r.title, style: GoogleFonts.nunitoSans(fontSize: 13.5, fontWeight: FontWeight.w800)),
                Text(r.reason, style: GoogleFonts.nunitoSans(fontSize: 12, color: AppColors.textSecondary)),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: r.progress,
                    minHeight: 8,
                    backgroundColor: AppColors.surfaceMuted,
                    valueColor: AlwaysStoppedAnimation(
                      r.status == RecallStatus.completed ? AppColors.leafDark : AppColors.error,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '${r.completedCount}/${r.targetCount} units serviced · Batch ${r.batchId} · '
                  'Created ${dateFmt.format(r.createdAt)} · ${r.affectedCities.join(', ')}',
                  style: GoogleFonts.nunitoSans(fontSize: 11.5, fontWeight: FontWeight.w700, color: AppColors.textMuted),
                ),
                if (r.status == RecallStatus.active) ...[
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () => widget.provider.advanceRecallProgress(r.id, delta: 5),
                    icon: const Icon(Icons.add_task_rounded, size: 16),
                    label: const Text('Log +5 Serviced'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }
}
