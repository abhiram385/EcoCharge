/// Reviews, reported problems and the service desk queue.
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../theme/app_theme.dart';
import '../partner_api.dart';
import '../partner_provider.dart';
import 'live_screen.dart' show riderLine;
import 'partner_ui.dart';

class ReviewsScreen extends StatelessWidget {
  const ReviewsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final api = PartnerApi();
    final partner = context.watch<PartnerProvider>();
    final org = partner.current?.orgId;
    return PartnerPage(
      title: 'Reviews',
      child: PartnerList<List<dynamic>>(
        key: ValueKey(org),
        load: () async => (await api.get('/reviews', {'orgId': '$org'}))['reviews'] as List,
        children: (context, reviews, reload) => [
          if (reviews.isEmpty) const Note('No reviews yet.'),
          for (final r in reviews)
            Panel(children: [
              Heading('${'★' * (r['stars'] as int)}  ${r['outlet']}'),
              Note('${r['rider']} · ${when(r['createdAt'])}'),
              if (r['body'] != null) Note(r['body']),
              if (r['reply'] != null)
                Note('You replied: ${r['reply']}')
              else if (partner.can('review.reply'))
                TextButton(
                  onPressed: () async {
                    final values = await showForm(
                        context, 'Reply (you get one)', const [Field('reply', 'Your reply')]);
                    if (values == null || !context.mounted) return;
                    await runPartnerAction(context, () => api.post('/reviews/${r['id']}/reply', values));
                    await reload();
                  },
                  child: const Text('Reply'),
                ),
            ]),
        ],
      ),
    );
  }
}

class IncidentsScreen extends StatelessWidget {
  const IncidentsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final api = PartnerApi();
    final org = context.watch<PartnerProvider>().current?.orgId;
    return PartnerPage(
      title: 'Reported problems',
      child: PartnerList<List<dynamic>>(
        key: ValueKey(org),
        load: () async => (await api.get('/incidents', {'orgId': '$org'}))['incidents'] as List,
        children: (context, incidents, reload) => [
          if (incidents.isEmpty) const Note('Nothing reported.'),
          for (final i in incidents)
            Panel(children: [
              Heading('${'${i['kind']}'.replaceAll('_', ' ')} · ${i['outlet']}'),
              Note('${i['status']} · ${when(i['createdAt'])}'),
              Note(i['notes']),
              if (i['rider'] != null) Note(riderLine(i['rider'])),
              if (i['resolution'] != null) Note('Resolution: ${i['resolution']}'),
              TextButton(
                onPressed: () async {
                  final values = await showForm(context, 'Update', [
                    Field('status', 'Status', type: FieldType.choice, initial: i['status'], options: const {
                      'open': 'Open',
                      'investigating': 'Investigating',
                      'resolved': 'Resolved',
                    }),
                    const Field('resolution', 'What was done (the rider sees it)', optional: true),
                  ]);
                  if (values == null || !context.mounted) return;
                  await runPartnerAction(context, () => api.patch('/incidents/${i['id']}', values));
                  await reload();
                },
                child: const Text('Update'),
              ),
            ]),
        ],
      ),
    );
  }
}

class DeskQueueScreen extends StatelessWidget {
  const DeskQueueScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final api = PartnerApi();
    final org = context.watch<PartnerProvider>().current?.orgId;
    return PartnerPage(
      title: 'Service desk',
      child: PartnerList<List<dynamic>>(
        key: ValueKey(org),
        load: () async => (await api.get('/care/tickets', {'orgId': '$org'}))['tickets'] as List,
        children: (context, tickets, reload) => [
          if (tickets.isEmpty) const Note('No tickets have been sent to you.'),
          for (final t in tickets)
            Panel(children: [
              Heading(t['description']),
              Note('${'${t['status']}'.replaceAll('_', ' ')} · opened ${when(t['openedAt'])}'),
              Note(riderLine(t['rider'])),
              if (t['health'] == null)
                const Note('The owner has not shared battery health.', color: AppColors.textMuted)
              else ...[
                Note('Charge ${t['health']['batteryLevelPct']}% of ${t['health']['batteryCapacityKwh']} kWh'
                    '${t['health']['alertGrade'] == null ? '' : ' · alert: ${t['health']['alertGrade']}'}'),
                Note('${t['health']['sessionsLast30Days']} charges, ${t['health']['kwhLast30Days']} kWh in 30 days'),
              ],
              if (t['deskNote'] != null) Note('Your note: ${t['deskNote']}'),
              TextButton(
                onPressed: () async {
                  final values = await showForm(context, 'Update ticket', [
                    Field('status', 'Status', type: FieldType.choice, initial: t['status'], options: const {
                      'open': 'Open',
                      'in_progress': 'In progress',
                      'closed': 'Closed',
                    }),
                    const Field('note', 'Note to the rider', optional: true),
                  ]);
                  if (values == null || !context.mounted) return;
                  await runPartnerAction(context, () => api.patch('/care/tickets/${t['id']}', values));
                  await reload();
                },
                child: const Text('Update'),
              ),
            ]),
        ],
      ),
    );
  }
}
