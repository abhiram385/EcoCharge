import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../partner_api.dart';
import '../partner_provider.dart';
import 'partner_ui.dart';

/// Lists the caller's stations or swap points; tapping one opens [open].
class OutletPicker extends StatelessWidget {
  final String title;
  final String kind; // stations | swap-points
  final Widget Function(String id, String name) open;

  const OutletPicker({super.key, required this.title, required this.kind, required this.open});

  @override
  Widget build(BuildContext context) {
    final org = context.watch<PartnerProvider>().current?.orgId;
    return PartnerPage(
      title: title,
      child: PartnerList<List<dynamic>>(
        key: ValueKey(org),
        load: () async => (await PartnerApi().get('/orgs/$org/$kind'))['outlets'] as List,
        children: (context, outlets, reload) => [
          if (outlets.isEmpty) const Note('No outlets here yet.'),
          for (final o in outlets)
            Panel(
              onTap: () => openPartner(context, open(o['id'] as String, o['name'] as String)),
              children: [Heading(o['name']), Note('${o['address'] ?? ''} · ${o['status']}')],
            ),
        ],
      ),
    );
  }
}
