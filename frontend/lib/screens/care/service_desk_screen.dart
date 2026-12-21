import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../care/care_remote.dart';
import '../../care/care_store.dart';
import '../../models/models.dart';
import '../../partner/screens/partner_ui.dart';

/// Where a rider sends a ticket, and says who may see the vehicle's battery.
class ServiceDeskScreen extends StatelessWidget {
  final Vehicle vehicle;
  const ServiceDeskScreen({super.key, required this.vehicle});

  @override
  Widget build(BuildContext context) {
    final remote = CareRemote();
    final store = context.watch<CareStore>();
    final unsent = store.ticketsFor(vehicle.id).where((t) => !t.closed && t.deskId == null).toList();

    return PartnerPage(
      title: 'Service desks',
      child: PartnerList<({List<dynamic> desks, Set<String> consents})>(
        load: remote.desks,
        children: (context, data, reload) => [
          if (data.desks.isEmpty) const Note('No service desk has joined EcoCharge yet.'),
          for (final d in data.desks)
            Panel(children: [
              Heading(d['name']),
              Note(d['address'] ?? ''),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Let them see this battery'),
                subtitle: Text('${vehicle.displayName}: charge level, capacity, recent charging'),
                value: data.consents.contains('${vehicle.id}|${d['id']}'),
                onChanged: (on) async {
                  await runPartnerAction(context, () => remote.consent(vehicle.id, d['id'] as String, on));
                  await reload();
                },
              ),
              for (final ticket in unsent)
                TextButton(
                  onPressed: () async {
                    await runPartnerAction(context, () => store.sendToDesk(ticket.id, d['id'] as String),
                        done: 'Sent');
                    await reload();
                  },
                  child: Text('Send "${ticket.description}"'),
                ),
            ]),
        ],
      ),
    );
  }
}
