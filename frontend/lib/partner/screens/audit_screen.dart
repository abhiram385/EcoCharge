import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../partner_api.dart';
import '../partner_provider.dart';
import 'money_actions.dart';
import 'partner_ui.dart';

/// Who did what in this organisation.
class AuditScreen extends StatelessWidget {
  const AuditScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final org = context.watch<PartnerProvider>().current?.orgId;
    return PartnerPage(
      title: 'Activity log',
      actions: [
        IconButton(
          tooltip: 'Download',
          icon: const Icon(Icons.download_rounded),
          onPressed: () => shareCsv(context, '/orgs/$org/audit', 'ecocharge-audit-log.csv'),
        ),
      ],
      child: PartnerList<List<dynamic>>(
        key: ValueKey(org),
        load: () async => (await PartnerApi().get('/orgs/$org/audit'))['entries'] as List,
        children: (context, entries, reload) => [
          if (entries.isEmpty) const Note('Nothing recorded yet.'),
          for (final e in entries)
            Panel(children: [
              Heading('${e['action']}'.replaceAll(RegExp(r'[._]'), ' ')),
              Note('${e['person'] ?? 'System'} · ${when(e['at'])}'),
            ]),
        ],
      ),
    );
  }
}
