import 'package:flutter/material.dart';
import '../../partner/screens/partner_ui.dart';
import '../../services/api_service.dart';
import '../../theme/app_theme.dart';

/// Messages for this account: cancelled bookings, payouts, stock alerts.
class NotificationsScreen extends StatelessWidget {
  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final api = ApiService();
    return PartnerPage(
      title: 'Notifications',
      child: PartnerList<List<dynamic>>(
        load: () async => (await api.getJson('/api/notifications'))['notifications'] as List,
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
