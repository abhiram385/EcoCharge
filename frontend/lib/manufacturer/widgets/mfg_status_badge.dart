import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../theme/app_theme.dart';
import '../models/mfg_models.dart';

/// Status pill that always combines color + icon + text so status is never
/// conveyed by color alone.
class MfgStatusBadge extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;
  final Color? background;
  final bool compact;

  const MfgStatusBadge({
    super.key,
    required this.label,
    required this.icon,
    required this.color,
    this.background,
    this.compact = false,
  });

  factory MfgStatusBadge.battery(BatteryStatus status, {bool compact = false}) {
    final (icon, color, bg) = switch (status) {
      BatteryStatus.inProduction => (Icons.precision_manufacturing_rounded, AppColors.deepAzure, AppColors.chromeMist),
      BatteryStatus.inTransit => (Icons.local_shipping_rounded, const Color(0xFF0277BD), const Color(0xFFE1F5FE)),
      BatteryStatus.inStock => (Icons.inventory_2_rounded, AppColors.textSecondary, AppColors.surfaceMuted),
      BatteryStatus.active => (Icons.check_circle_rounded, AppColors.leafDark, AppColors.leafPale),
      BatteryStatus.charging => (Icons.bolt_rounded, const Color(0xFFB26A00), AppColors.sunPale),
      BatteryStatus.faulty => (Icons.error_rounded, AppColors.error, const Color(0xFFFFEAE6)),
      BatteryStatus.recalled => (Icons.warning_amber_rounded, const Color(0xFFAD3E00), const Color(0xFFFFF0E5)),
      BatteryStatus.stolen => (Icons.gpp_bad_rounded, const Color(0xFF8E24AA), const Color(0xFFF6E7FA)),
      BatteryStatus.recycled => (Icons.recycling_rounded, const Color(0xFF455A64), const Color(0xFFECEFF1)),
    };
    return MfgStatusBadge(label: status.label, icon: icon, color: color, background: bg, compact: compact);
  }

  factory MfgStatusBadge.severity(AlertSeverity severity, {bool compact = false}) {
    final (icon, color, bg) = switch (severity) {
      AlertSeverity.info => (Icons.info_rounded, AppColors.deepAzure, const Color(0xFFE1F5FE)),
      AlertSeverity.warning => (Icons.warning_rounded, const Color(0xFF9C5D00), AppColors.sunPale),
      AlertSeverity.critical => (Icons.dangerous_rounded, const Color(0xFFB42318), const Color(0xFFFFEAE6)),
    };
    return MfgStatusBadge(label: severity.label, icon: icon, color: color, background: bg, compact: compact);
  }

  factory MfgStatusBadge.alertStatus(AlertStatus status, {bool compact = false}) {
    final (icon, color, bg) = switch (status) {
      AlertStatus.open => (Icons.radio_button_checked_rounded, const Color(0xFFB42318), const Color(0xFFFFEAE6)),
      AlertStatus.acknowledged => (Icons.visibility_rounded, const Color(0xFF9C5D00), AppColors.sunPale),
      AlertStatus.assigned => (Icons.assignment_ind_rounded, AppColors.deepAzure, const Color(0xFFE1F5FE)),
      AlertStatus.resolved => (Icons.task_alt_rounded, AppColors.leafDark, AppColors.leafPale),
    };
    return MfgStatusBadge(label: status.label, icon: icon, color: color, background: bg, compact: compact);
  }

  factory MfgStatusBadge.retailer(RetailerStatus status, {bool compact = false}) {
    final (icon, color, bg) = switch (status) {
      RetailerStatus.active => (Icons.verified_rounded, AppColors.leafDark, AppColors.leafPale),
      RetailerStatus.suspended => (Icons.block_rounded, const Color(0xFFB42318), const Color(0xFFFFEAE6)),
      RetailerStatus.onboarding => (Icons.hourglass_top_rounded, const Color(0xFF9C5D00), AppColors.sunPale),
    };
    return MfgStatusBadge(label: status.label, icon: icon, color: color, background: bg, compact: compact);
  }

  factory MfgStatusBadge.claim(ClaimStatus status, {bool compact = false}) {
    final (icon, color, bg) = switch (status) {
      ClaimStatus.pending => (Icons.schedule_rounded, const Color(0xFF9C5D00), AppColors.sunPale),
      ClaimStatus.underReview => (Icons.fact_check_rounded, AppColors.deepAzure, const Color(0xFFE1F5FE)),
      ClaimStatus.approved => (Icons.check_circle_rounded, AppColors.leafDark, AppColors.leafPale),
      ClaimStatus.rejected => (Icons.cancel_rounded, const Color(0xFFB42318), const Color(0xFFFFEAE6)),
    };
    return MfgStatusBadge(label: status.label, icon: icon, color: color, background: bg, compact: compact);
  }

  factory MfgStatusBadge.rollout(RolloutStatus status, {bool compact = false}) {
    final (icon, color, bg) = switch (status) {
      RolloutStatus.draft => (Icons.edit_note_rounded, AppColors.textSecondary, AppColors.surfaceMuted),
      RolloutStatus.rollingOut => (Icons.sync_rounded, AppColors.deepAzure, const Color(0xFFE1F5FE)),
      RolloutStatus.paused => (Icons.pause_circle_rounded, const Color(0xFF9C5D00), AppColors.sunPale),
      RolloutStatus.completed => (Icons.check_circle_rounded, AppColors.leafDark, AppColors.leafPale),
    };
    return MfgStatusBadge(label: status.label, icon: icon, color: color, background: bg, compact: compact);
  }

  factory MfgStatusBadge.recovery(RecoveryStatus status, {bool compact = false}) {
    final (icon, color, bg) = switch (status) {
      RecoveryStatus.flagged => (Icons.flag_rounded, const Color(0xFFB42318), const Color(0xFFFFEAE6)),
      RecoveryStatus.tracking => (Icons.my_location_rounded, AppColors.deepAzure, const Color(0xFFE1F5FE)),
      RecoveryStatus.immobilized => (Icons.lock_rounded, const Color(0xFF6A1B9A), const Color(0xFFF3E5F5)),
      RecoveryStatus.recovered => (Icons.verified_user_rounded, AppColors.leafDark, AppColors.leafPale),
      RecoveryStatus.closed => (Icons.archive_rounded, const Color(0xFF455A64), const Color(0xFFECEFF1)),
    };
    return MfgStatusBadge(label: status.label, icon: icon, color: color, background: bg, compact: compact);
  }

  factory MfgStatusBadge.recall(RecallStatus status, {bool compact = false}) {
    final (icon, color, bg) = switch (status) {
      RecallStatus.active => (Icons.campaign_rounded, const Color(0xFFB42318), const Color(0xFFFFEAE6)),
      RecallStatus.paused => (Icons.pause_circle_rounded, const Color(0xFF9C5D00), AppColors.sunPale),
      RecallStatus.completed => (Icons.task_alt_rounded, AppColors.leafDark, AppColors.leafPale),
    };
    return MfgStatusBadge(label: status.label, icon: icon, color: color, background: bg, compact: compact);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 10,
        vertical: compact ? 3 : 5,
      ),
      decoration: BoxDecoration(
        color: background ?? color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: compact ? 12 : 14, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: GoogleFonts.nunitoSans(
              fontSize: compact ? 11 : 12,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
