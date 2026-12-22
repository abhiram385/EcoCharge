import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../manufacturer/screens/manufacturer_shell.dart';
import '../partner/partner_provider.dart';
import '../providers/auth_provider.dart';
import '../screens/auth/name_screen.dart';
import '../partner/screens/partner_home_screen.dart';
import '../screens/hub/landing_hub_screen.dart';
import '../services/logout.dart';
import 'app_role.dart';

/// The first screen after sign-in. Each role gets its own and no way across:
/// changing role means logging out.
Widget roleHome() => Builder(builder: (context) {
      final user = context.read<AuthProvider?>()?.user;
      if (user != null && (user.name ?? '').trim().isEmpty) return const NameScreen();
      return _homeFor(SignInRole.current);
    });

Widget _homeFor(SignInRole role) => switch (role) {
      SignInRole.customer => const LandingHubScreen(),
      SignInRole.retailer => const _Gate(SignInRole.retailer),
      SignInRole.manufacturer => const _Gate(SignInRole.manufacturer),
    };

class _Gate extends StatefulWidget {
  final SignInRole role;
  const _Gate(this.role);

  @override
  State<_Gate> createState() => _GateState();
}

class _GateState extends State<_Gate> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => context.read<PartnerProvider>().load());
  }

  @override
  Widget build(BuildContext context) {
    final partner = context.watch<PartnerProvider>();
    if (!partner.loaded) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    // A retailer with no business yet sees only the application button.
    if (widget.role == SignInRole.retailer) return const PartnerHomeScreen();
    if (partner.isManufacturer) return const ManufacturerShell();
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(partner.error == null ? "This number isn't registered as a manufacturer." : 'Could not check your access.',
                textAlign: TextAlign.center),
            const SizedBox(height: 16),
            if (partner.error != null)
              TextButton(onPressed: () => context.read<PartnerProvider>().load(), child: const Text('Try again')),
            TextButton(onPressed: () => confirmAndLogout(context), child: const Text('Log out')),
          ]),
        ),
      ),
    );
  }
}
