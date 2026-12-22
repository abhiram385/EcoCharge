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

class WarrantyClaimsScreen extends StatefulWidget {
  final ManufacturerProvider provider;
  const WarrantyClaimsScreen({super.key, required this.provider});

  @override
  State<WarrantyClaimsScreen> createState() => _WarrantyClaimsScreenState();
}

class _WarrantyClaimsScreenState extends State<WarrantyClaimsScreen> {
  ClaimStatus? _filter;

  Future<void> _decide(WarrantyClaim claim, ClaimStatus decision) async {
    final ctrl = TextEditingController();
    final isReject = decision == ClaimStatus.rejected;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: Text(
          '${isReject ? 'Reject' : 'Approve'} ${claim.id}',
          style: GoogleFonts.baloo2(fontWeight: FontWeight.w800, color: AppColors.deepAzure),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Pack ${claim.batterySerial} · ${claim.issueTitle}',
              style: GoogleFonts.nunitoSans(fontWeight: FontWeight.w700, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              maxLines: 3,
              decoration: InputDecoration(
                labelText: 'Decision reason (required)',
                hintText: isReject
                    ? 'e.g., Physical water ingress outside coverage'
                    : 'e.g., Verified batch cell drift under warranty',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: isReject ? AppColors.error : AppColors.leafGreen,
              foregroundColor: Colors.white,
            ),
            onPressed: () {
              if (ctrl.text.trim().isEmpty) return;
              Navigator.pop(ctx, true);
            },
            child: Text(isReject ? 'Reject Claim' : 'Approve Claim'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      await widget.provider.decideClaim(
        claimId: claim.id,
        status: decision,
        reason: ctrl.text.trim(),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${claim.id} marked ${decision.label}.')),
        );
      }
    }
  }

  void _showEvidence(WarrantyClaim claim) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Evidence — ${claim.id}',
                style: GoogleFonts.baloo2(fontSize: 19, fontWeight: FontWeight.w800, color: AppColors.deepAzure),
              ),
              Text(
                '${claim.batterySerial} · Submitted by ${claim.retailerName}',
                style: GoogleFonts.nunitoSans(fontSize: 12.5, color: AppColors.textSecondary, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 14),
              for (final e in claim.evidence)
                Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceMuted,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        e.type == 'photo'
                            ? Icons.photo_camera_rounded
                            : (e.type == 'invoice' ? Icons.receipt_long_rounded : Icons.analytics_rounded),
                        color: AppColors.deepAzure,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(e.title, style: GoogleFonts.nunitoSans(fontWeight: FontWeight.w800, color: AppColors.deepAzure)),
                            Text(e.summary, style: GoogleFonts.nunitoSans(fontSize: 12, color: AppColors.textSecondary)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.provider.claims.where((c) => _filter == null || c.status == _filter).toList();
    final inr = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);
    final dateFmt = DateFormat('d MMM yyyy');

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
                  selected: _filter == null,
                  onSelected: (_) => setState(() => _filter = null),
                ),
                const SizedBox(width: 8),
                for (final st in ClaimStatus.values) ...[
                  FilterChip(
                    label: Text(st.label),
                    selected: _filter == st,
                    onSelected: (_) => setState(() => _filter = _filter == st ? null : st),
                  ),
                  const SizedBox(width: 8),
                ],
              ],
            ),
          ),
        ),
        Expanded(
          child: items.isEmpty
              ? MfgEmptyView(
                  icon: Icons.verified_user_outlined,
                  title: 'No warranty claims',
                  message: 'No claims match the selected status filter.',
                  actionLabel: 'Show all',
                  onAction: () => setState(() => _filter = null),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                  itemCount: items.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (context, i) {
                    final c = items[i];
                    final canDecide = c.status == ClaimStatus.pending || c.status == ClaimStatus.underReview;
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
                                c.id,
                                style: GoogleFonts.baloo2(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.deepAzure,
                                ),
                              ),
                              MfgStatusBadge.claim(c.status, compact: true),
                              Text(
                                inr.format(c.estimatedCostInr),
                                style: GoogleFonts.nunitoSans(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.deepAzure,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            c.issueTitle,
                            style: GoogleFonts.nunitoSans(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          Text(
                            c.description,
                            style: GoogleFonts.nunitoSans(fontSize: 12, color: AppColors.textSecondary),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '${c.batterySerial} · ${c.retailerName} · ${c.customerName} · ${dateFmt.format(c.submittedAt)}',
                            style: GoogleFonts.nunitoSans(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textMuted,
                            ),
                          ),
                          if (c.decisionReason != null) ...[
                            const SizedBox(height: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: AppColors.surfaceMuted,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                '${c.status.label} by ${c.decidedBy ?? 'Admin'}: ${c.decisionReason}',
                                style: GoogleFonts.nunitoSans(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.deepAzure,
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              OutlinedButton.icon(
                                onPressed: () => _showEvidence(c),
                                icon: const Icon(Icons.attachment_rounded, size: 16),
                                label: Text('Evidence (${c.evidence.length})'),
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                ),
                              ),
                              OutlinedButton.icon(
                                onPressed: () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => BatteryDetailScreen(serial: c.batterySerial, provider: widget.provider),
                                  ),
                                ),
                                icon: const Icon(Icons.battery_std_rounded, size: 16),
                                label: const Text('Pack'),
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                ),
                              ),
                              if (canDecide) ...[
                                ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: AppColors.leafGreen,
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                  ),
                                  onPressed: () => _decide(c, ClaimStatus.approved),
                                  icon: const Icon(Icons.check_rounded, size: 16),
                                  label: const Text('Approve'),
                                ),
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: AppColors.error,
                                    side: const BorderSide(color: AppColors.error),
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                  ),
                                  onPressed: () => _decide(c, ClaimStatus.rejected),
                                  icon: const Icon(Icons.close_rounded, size: 16),
                                  label: const Text('Reject'),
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
