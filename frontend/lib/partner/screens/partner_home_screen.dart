import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../theme/app_theme.dart';
import '../../screens/notifications/notifications_screen.dart';
import '../../services/logout.dart';
import '../../providers/auth_provider.dart';
import '../partner_api.dart';
import '../partner_provider.dart';
import 'apply_screen.dart';
import 'audit_screen.dart';
import 'earnings_screen.dart';
import 'live_screen.dart';
import 'outlet_picker.dart';
import 'outlets_screen.dart';
import 'partner_ui.dart';
import 'reports_screen.dart';
import 'service_screens.dart';
import 'settings_screen.dart';
import 'stock_screen.dart';
import 'tariffs_screen.dart';
import 'team_screen.dart';

/// One entry on the partner home, shown only if the role allows [action].
class PartnerSection {
  final String action;
  final IconData icon;
  final String title;
  final String detail;
  final Widget Function() screen;
  const PartnerSection(this.action, this.icon, this.title, this.detail, this.screen);
}

final partnerSections = <PartnerSection>[
  PartnerSection(
      'live.view',
      Icons.sensors_rounded,
      'Live operations',
      'Sessions, bookings and check-in',
      () => OutletPicker(
          title: 'Live operations', kind: 'stations', open: (id, name) => LiveScreen(stationId: id, name: name))),
  PartnerSection(
      'inventory.view',
      Icons.battery_charging_full_rounded,
      'Swap stock',
      'Battery packs and scanning',
      () => OutletPicker(
          title: 'Swap stock', kind: 'swap-points', open: (id, name) => StockScreen(swapPointId: id, name: name))),
  PartnerSection('tariff.view', Icons.sell_rounded, 'Prices', 'Tariffs and off-peak times', () => const TariffsScreen()),
  PartnerSection('outlet.read', Icons.storefront_rounded, 'Outlets', 'Stations, swap points and connectors',
      () => const OutletsScreen()),
  PartnerSection('earnings.read', Icons.currency_rupee_rounded, 'Money', 'Earnings, payouts, statements and invoices',
      () => const EarningsScreen()),
  PartnerSection('reports.read', Icons.bar_chart_rounded, 'Reports', 'Busy hours, energy, swaps and outlet comparison',
      () => const ReportsScreen()),
  PartnerSection('incident.read', Icons.flag_rounded, 'Reported problems', 'What riders have flagged',
      () => const IncidentsScreen()),
  PartnerSection('review.read', Icons.star_rounded, 'Reviews', 'Read and reply', () => const ReviewsScreen()),
  PartnerSection('ticket.read', Icons.support_agent_rounded, 'Service desk', 'Tickets riders have sent you',
      () => const DeskQueueScreen()),
  PartnerSection('org.update', Icons.tune_rounded, 'Business settings', 'Profile, refund limits and booking rules',
      () => const SettingsScreen()),
  PartnerSection('audit.read', Icons.history_edu_rounded, 'Activity log', 'Who changed what', () => const AuditScreen()),
  PartnerSection('team.read', Icons.group_rounded, 'Team', 'Managers and the outlets they run', () => const TeamScreen()),
];

class PartnerHomeScreen extends StatelessWidget {
  const PartnerHomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final partner = context.watch<PartnerProvider>();
    final current = partner.current;
    return PartnerPage(
      title: 'Retailer',
      actions: [
        IconButton(
          tooltip: 'Notifications',
          onPressed: () => openPartner(context, const NotificationsScreen()),
          icon: const Icon(Icons.notifications_rounded),
        ),
        IconButton(
          tooltip: 'Log out',
          onPressed: () => confirmAndLogout(context),
          icon: const Icon(Icons.logout_rounded),
        ),
        IconButton(
          tooltip: 'Refresh',
          onPressed: () => context.read<PartnerProvider>().load(),
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Heading('Hey ${context.watch<AuthProvider?>()?.user?.name ?? 'there'}'),
          ),
          for (final invite in partner.invites)
            Panel(children: [
              Heading('${invite.orgName} invited you'),
              const Note('Accept to manage their outlets.'),
              TextButton(
                onPressed: () async {
                  await runPartnerAction(context, () => PartnerApi().post('/invites/${invite.id}/accept'),
                      done: 'You are on the team');
                  if (context.mounted) await context.read<PartnerProvider>().load();
                },
                child: const Text('Accept'),
              ),
            ]),
          if (partner.active.length > 1)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Wrap(spacing: 8, runSpacing: 4, children: [
                for (final m in partner.active)
                  ChoiceChip(
                    label: Text('${m.orgName} (${m.roleLabel})'),
                    selected: m.orgId == current?.orgId,
                    onSelected: (_) => context.read<PartnerProvider>().select(m.orgId),
                  ),
              ]),
            ),
          if (current != null) ...[
            Panel(children: [
              Heading(current.orgName),
              Note(current.roleLabel),
              if (current.orgStatus == 'applied') const Note('Your application is being reviewed.'),
              if (current.orgStatus == 'suspended')
                Note('Suspended: ${current.orgStatusReason ?? 'contact EcoCharge'}', color: AppColors.error),
            ]),
            for (final section in partnerSections)
              if (partner.can(section.action))
                Panel(
                  onTap: () => openPartner(context, PartnerGuard(action: section.action, builder: (_) => section.screen())),
                  children: [
                    Row(children: [
                      Icon(section.icon, color: AppColors.skyBlue),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Heading(section.title),
                          Note(section.detail),
                        ]),
                      ),
                      const Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
                    ]),
                  ],
                ),
          ] else if (partner.invites.isEmpty)
            ...[
            const Note('You are not part of a partner organisation yet.'),
            TextButton(
              onPressed: () => openPartner(context, const ApplyScreen()),
              child: const Text('Become a partner'),
            ),
          ],
        ],
      ),
    );
  }
}
