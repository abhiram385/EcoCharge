import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../widgets/aero/energy_orb_button.dart';
import '../partner_api.dart';
import '../partner_provider.dart';
import 'partner_ui.dart';

class ApplyScreen extends StatelessWidget {
  const ApplyScreen({super.key});

  Future<void> _apply(BuildContext context) async {
    final values = await showForm(context, 'Your business', const [
      Field('legalName', 'Registered business name'),
      Field('displayName', 'Name riders will see'),
      Field('gstNumber', 'GST number (optional)', optional: true),
      Field('address', 'Business address'),
      Field('outletKinds', 'What you run', type: FieldType.many, options: {
        'charging': 'Charging stations',
        'swap': 'Swap points',
        'service_desk': 'Service desk',
      }),
    ]);
    if (values == null || !context.mounted) return;
    final ok = await runPartnerAction(context, () => PartnerApi().post('/apply', values),
        done: 'Application sent. EcoCharge will review it.');
    if (ok == null || !context.mounted) return;
    await context.read<PartnerProvider>().load();
    if (context.mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => PartnerPage(
        title: 'Become a partner',
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const Panel(children: [
              Heading('Run chargers or swap points on EcoCharge'),
              Note('EcoCharge sells each charge or swap to the rider and pays you as the supplier, every week.'),
              Note('You will confirm with a one-time code before the application is sent.'),
            ]),
            EnergyOrbButton(label: 'Start application', green: true, onPressed: () => _apply(context)),
          ],
        ),
      );
}
