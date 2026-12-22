import '../../roles/app_role.dart';
import 'package:flutter/material.dart';
import '../../partner/screens/partner_ui.dart';
import '../../services/api_service.dart';
import '../../theme/app_theme.dart';

/// Messages for this account: cancelled bookings, payouts, stock alerts.
class NotificationsScreen extends StatelessWidget {
  const NotificationsScreen({super.key});

  Future<void> _preferences(BuildContext context, ApiService api) async {
    final data = await runPartnerAction(context, () => api.getJson('/api/notifications/preferences'));
    if (data is! Map || !context.mounted) return;
    final now = data['preferences'] as Map;
    const labels = {
      'sms': 'Also send SMS',
      'bookingUpdates': 'Booking changes',
      'lowStock': 'Low swap stock',
      'payouts': 'Payouts',
      'reviews': 'Reviews',
    };
    final values = await showForm(context, 'What to tell me about', [
      for (final l in labels.entries) Field(l.key, l.value, type: FieldType.toggle, initial: now[l.key]),
    ]);
    if (values == null || !context.mounted) return;
    await runPartnerAction(context, () => api.send('PATCH', '/api/notifications/preferences', body: values),
        done: 'Saved');
  }

  @override
  Widget build(BuildContext context) {
    final api = ApiService();
    return PartnerPage(
      title: 'Notifications',
      actions: [
        IconButton(
          tooltip: 'What to tell me about',
          icon: const Icon(Icons.tune_rounded),
          onPressed: () => _preferences(context, api),
        ),
      ],
      child: PartnerList<List<dynamic>>(
        load: () async => (await api.getJson('/api/notifications?audience=${SignInRole.current.name}'))['notifications'] as List,
        children: (context, notes, reload) => [
          if (notes.isEmpty) const Note('Nothing yet.'),
          for (final n in notes)
            Panel(
              onTap: n['read'] == true
                  ? null
                  : () async {
                      await runPartnerAction(context, () => api.send('POST', '/api/notifications/${n['id']}/read'));
                      await reload();
                    },
              children: [
                Row(children: [
                  if (n['read'] != true) const Icon(Icons.circle, size: 10, color: AppColors.skyBlue),
                  if (n['read'] != true) const SizedBox(width: 8),
                  Expanded(child: Heading(n['title'])),
                ]),
                Note(n['body']),
                Note(when(n['createdAt']), color: AppColors.textMuted),
              ],
            ),
        ],
      ),
    );
  }
}
