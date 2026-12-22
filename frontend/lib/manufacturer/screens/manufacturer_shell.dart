import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import '../../theme/app_theme.dart';
import '../../widgets/aero/aero_background.dart';
import '../../widgets/motion/pill_nav_bar.dart';
import '../../providers/auth_provider.dart';
import '../../services/logout.dart';
import '../providers/manufacturer_provider.dart';
import '../widgets/mfg_state_views.dart';
import 'alerts_screen.dart';
import 'analytics_recalls_screen.dart';
import 'audit_settings_screen.dart';
import 'battery_registry_screen.dart';
import 'dashboard_screen.dart';
import 'firmware_bms_screen.dart';
import 'recovery_mode_screen.dart';
import 'retailers_screen.dart';
import 'warranty_claims_screen.dart';

class MfgNavDestination {
  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final String subtitle;

  const MfgNavDestination({
    required this.label,
    required this.icon,
    required this.selectedIcon,
    required this.subtitle,
  });
}

class ManufacturerShell extends StatefulWidget {
  final int initialIndex;
  const ManufacturerShell({super.key, this.initialIndex = 0});

  @override
  State<ManufacturerShell> createState() => _ManufacturerShellState();
}

class _ManufacturerShellState extends State<ManufacturerShell> {
  late int _index = widget.initialIndex;

  static const _destinations = [
    MfgNavDestination(
      label: 'Dashboard',
      icon: Icons.dashboard_outlined,
      selectedIcon: Icons.dashboard_rounded,
      subtitle: 'Fleet KPIs, health distribution & map',
    ),
    MfgNavDestination(
      label: 'Batteries',
      icon: Icons.battery_std_outlined,
      selectedIcon: Icons.battery_charging_full_rounded,
      subtitle: '12-pack registry & lifecycle',
    ),
    MfgNavDestination(
      label: 'Alerts',
      icon: Icons.notifications_outlined,
      selectedIcon: Icons.notifications_active_rounded,
      subtitle: 'Fault triage & assignments',
    ),
    MfgNavDestination(
      label: 'Retailers',
      icon: Icons.storefront_outlined,
      selectedIcon: Icons.storefront_rounded,
      subtitle: 'Partners, permissions & performance',
    ),
    MfgNavDestination(
      label: 'Warranty',
      icon: Icons.verified_user_outlined,
      selectedIcon: Icons.verified_user_rounded,
      subtitle: 'Claims queue & evidence',
    ),
    MfgNavDestination(
      label: 'Firmware',
      icon: Icons.memory_outlined,
      selectedIcon: Icons.memory_rounded,
      subtitle: 'OTA rollouts & BMS limits',
    ),
    MfgNavDestination(
      label: 'Recovery',
      icon: Icons.gpp_maybe_outlined,
      selectedIcon: Icons.gpp_maybe_rounded,
      subtitle: 'Stolen pack tracking',
    ),
    MfgNavDestination(
      label: 'Recalls',
      icon: Icons.analytics_outlined,
      selectedIcon: Icons.analytics_rounded,
      subtitle: 'Batch failure rates & CSV export',
    ),
    MfgNavDestination(
      label: 'Audit',
      icon: Icons.history_edu_outlined,
      selectedIcon: Icons.history_edu_rounded,
      subtitle: 'Audit log & account settings',
    ),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final mfg = context.read<ManufacturerProvider>();
      if (mfg.dashboard == null && !mfg.isLoading) {
        mfg.loadAll();
      }
    });
  }

  void _navigateTo(int i) => setState(() => _index = i);

  void _openMoreSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Text(
                  'More Modules',
                  style: GoogleFonts.baloo2(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: AppColors.deepAzure,
                  ),
                ),
              ),
              for (var i = 4; i < _destinations.length; i++)
                ListTile(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  selected: _index == i,
                  selectedTileColor: AppColors.skyBlue.withValues(alpha: 0.12),
                  leading: Icon(
                    _index == i ? _destinations[i].selectedIcon : _destinations[i].icon,
                    color: AppColors.deepAzure,
                  ),
                  title: Text(
                    _destinations[i].label,
                    style: GoogleFonts.nunitoSans(fontWeight: FontWeight.w800, color: AppColors.deepAzure),
                  ),
                  subtitle: Text(
                    _destinations[i].subtitle,
                    style: GoogleFonts.nunitoSans(fontSize: 12, color: AppColors.textSecondary),
                  ),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    _navigateTo(i);
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _signOut() => confirmAndLogout(context);

  @override
  Widget build(BuildContext context) {
    final mfg = context.watch<ManufacturerProvider>();
    final width = MediaQuery.sizeOf(context).width;
    final useRail = width >= 840;
    final extendedRail = width >= 1180;
    final current = _destinations[_index];

    final bodyContent = mfg.isLoading && mfg.dashboard == null
        ? const MfgLoadingView()
        : (mfg.error != null && mfg.dashboard == null)
            ? MfgErrorView(message: mfg.error!, onRetry: mfg.loadAll)
            : switch (_index) {
                0 => DashboardScreen(provider: mfg, onNavigate: _navigateTo),
                1 => BatteryRegistryScreen(provider: mfg),
                2 => AlertsScreen(provider: mfg),
                3 => RetailersScreen(provider: mfg),
                4 => WarrantyClaimsScreen(provider: mfg),
                5 => FirmwareBmsScreen(provider: mfg),
                6 => RecoveryModeScreen(provider: mfg),
                7 => AnalyticsRecallsScreen(provider: mfg),
                _ => AuditSettingsScreen(provider: mfg),
              };

    return Scaffold(
      body: AeroBackground(
        bubbleCount: 4,
        child: SafeArea(
          child: Row(
            children: [
              if (useRail)
                Container(
                  decoration: BoxDecoration(
                    color: AppColors.glassHighlight,
                    border: Border(right: BorderSide(color: AppColors.dewWhite.withValues(alpha: 0.9), width: 1.5)),
                  ),
                  child: Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 16, 12, 8),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 36,
                              height: 36,
                              decoration: const BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: AppColors.orbGradient,
                              ),
                              child: const Icon(Icons.bolt_rounded, color: Colors.white, size: 22),
                            ),
                            if (extendedRail) ...[
                              const SizedBox(width: 10),
                              Text(
                                'EcoCharge Mfg',
                                style: GoogleFonts.baloo2(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.deepAzure,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      Expanded(
                        child: SingleChildScrollView(
                          child: IntrinsicHeight(
                            child: NavigationRail(
                              backgroundColor: Colors.transparent,
                              extended: extendedRail,
                              selectedIndex: _index,
                              onDestinationSelected: _navigateTo,
                              indicatorColor: AppColors.skyBlue.withValues(alpha: 0.2),
                              selectedIconTheme: const IconThemeData(color: AppColors.deepAzure),
                              unselectedIconTheme: const IconThemeData(color: AppColors.textMuted),
                              selectedLabelTextStyle: GoogleFonts.nunitoSans(
                                fontWeight: FontWeight.w800,
                                color: AppColors.deepAzure,
                              ),
                              unselectedLabelTextStyle: GoogleFonts.nunitoSans(
                                fontWeight: FontWeight.w700,
                                color: AppColors.textSecondary,
                              ),
                              destinations: [
                                for (final d in _destinations)
                                  NavigationRailDestination(
                                    icon: Icon(d.icon),
                                    selectedIcon: Icon(d.selectedIcon),
                                    label: Text(d.label),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Log out',
                        onPressed: _signOut,
                        icon: const Icon(Icons.logout_rounded, color: AppColors.textSecondary),
                      ),
                      const SizedBox(height: 8),
                    ],
                  ),
                ),
              Expanded(
                child: Column(
                  children: [
                    _TopBar(
                      title: current.label,
                      subtitle: current.subtitle,
                      accountLabel: 'Hey ${context.watch<AuthProvider?>()?.user?.name ?? 'there'} · sample data',
                      onRefresh: mfg.loadAll,
                      onSignOut: _signOut,
                    ),
                    Expanded(child: bodyContent),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: useRail
          ? null
          : ClipRRect(
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                child: Container(
                  decoration: BoxDecoration(
                    color: AppColors.glassHighlight,
                    border: Border(top: BorderSide(color: AppColors.dewWhite.withValues(alpha: 0.9), width: 1.5)),
                  ),
                  child: PillNavBar(
                    currentIndex: _index < 4 ? _index : 4,
                    onTap: (i) {
                      if (i == 4) {
                        _openMoreSheet();
                      } else {
                        _navigateTo(i);
                      }
                    },
                    items: const [
                      PillNavItem(Icons.dashboard_outlined, Icons.dashboard_rounded, 'Home'),
                      PillNavItem(Icons.battery_std_outlined, Icons.battery_charging_full_rounded, 'Packs'),
                      PillNavItem(Icons.notifications_outlined, Icons.notifications_active_rounded, 'Alerts'),
                      PillNavItem(Icons.storefront_outlined, Icons.storefront_rounded, 'Retail'),
                      PillNavItem(Icons.grid_view_outlined, Icons.grid_view_rounded, 'More'),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}

class _TopBar extends StatelessWidget {
  final String title;
  final String subtitle;
  final String accountLabel;
  final VoidCallback onRefresh;
  final VoidCallback onSignOut;

  const _TopBar({
    required this.title,
    required this.subtitle,
    required this.accountLabel,
    required this.onRefresh,
    required this.onSignOut,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: GoogleFonts.baloo2(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: AppColors.deepAzure,
                    height: 1.05,
                  ),
                ),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.nunitoSans(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Refresh data',
            onPressed: onRefresh,
            icon: const Icon(Icons.refresh_rounded, color: AppColors.deepAzure),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: AppColors.glass,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: Colors.white),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.badge_rounded, size: 15, color: AppColors.deepAzure),
                const SizedBox(width: 5),
                Text(
                  accountLabel,
                  style: GoogleFonts.nunitoSans(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.deepAzure,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Log out',
            onPressed: onSignOut,
            icon: const Icon(Icons.logout_rounded, color: AppColors.textSecondary, size: 20),
          ),
        ],
      ),
    );
  }
}
