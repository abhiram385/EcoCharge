import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../partner/partner_provider.dart';
import '../partner/screens/admin_screen.dart';
import '../partner/screens/partner_ui.dart';
import '../providers/auth_provider.dart';
import '../services/api_service.dart';
import '../theme/app_theme.dart';

class AdminApp extends StatefulWidget {
  const AdminApp({super.key});

  @override
  State<AdminApp> createState() => _AdminAppState();
}

class _AdminAppState extends State<AdminApp> {
  bool? _signedIn;

  @override
  void initState() {
    super.initState();
    _restore();
  }

  Future<void> _restore() async {
    final signedIn = await ApiService().isLoggedIn;
    if (signedIn && mounted) await context.read<PartnerProvider>().load();
    if (mounted) setState(() => _signedIn = signedIn);
  }

  Future<void> _logout() async {
    context.read<PartnerProvider>().reset();
    await context.read<AuthProvider>().logout();
    if (mounted) setState(() => _signedIn = false);
  }

  @override
  Widget build(BuildContext context) {
    final partner = context.watch<PartnerProvider>();
    final Widget home;
    if (_signedIn == null) {
      home = const Scaffold(body: Center(child: CircularProgressIndicator()));
    } else if (!_signedIn!) {
      home = _AdminLogin(onSignedIn: _restore);
    } else if (partner.isAdmin) {
      home = _AdminHome(onLogout: _logout);
    } else {
      // Signed in but not an admin, or the check failed. Either way, show nothing else.
      home = Scaffold(
        body: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(partner.error == null ? 'This number is not a super admin.' : 'Could not check your access.'),
            TextButton(onPressed: _logout, child: const Text('Log out')),
          ]),
        ),
      );
    }
    return MaterialApp(
      key: ValueKey(_signedIn),
      title: 'EcoCharge Super Admin',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      home: home,
    );
  }
}

class _AdminLogin extends StatefulWidget {
  final Future<void> Function() onSignedIn;
  const _AdminLogin({required this.onSignedIn});

  @override
  State<_AdminLogin> createState() => _AdminLoginState();
}

class _AdminLoginState extends State<_AdminLogin> {
  final _phone = TextEditingController(text: '+91');
  final _code = TextEditingController();
  bool _sent = false;

  @override
  void dispose() {
    _phone.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final auth = context.read<AuthProvider>();
    final phone = _phone.text.replaceAll(' ', '');
    final ok = _sent ? await auth.verifyOtp(phone, _code.text.trim()) : await auth.requestOtp(phone);
    if (!mounted) return;
    if (!ok) return say(context, auth.error ?? 'That did not work');
    if (_sent) return widget.onSignedIn();
    setState(() {
      _sent = true;
      _code.text = auth.lastDevOtp ?? '';
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Heading('EcoCharge Super Admin'),
                TextField(controller: _phone, enabled: !_sent, decoration: const InputDecoration(labelText: 'Phone number')),
                if (_sent) TextField(controller: _code, decoration: const InputDecoration(labelText: 'Code')),
                const SizedBox(height: 16),
                ElevatedButton(onPressed: _submit, child: Text(_sent ? 'Log in' : 'Send code')),
              ]),
            ),
          ),
        ),
      );
}

class _AdminHome extends StatelessWidget {
  final VoidCallback onLogout;
  const _AdminHome({required this.onLogout});

  static const _phone = Field('phone', 'Phone number', initial: '+91');

  @override
  Widget build(BuildContext context) {
    final api = ApiService();

    Future<void> send(String method, String path, Future<void> Function() reload, [Object? body]) async {
      await runPartnerAction(context, () => api.send(method, '/api/admin$path', body: body), done: 'Saved');
      await reload();
    }

    Future<void> addManufacturer(Future<void> Function() reload) async {
      final values = await showForm(context, 'Add a manufacturer', const [Field('name', 'Name'), _phone]);
      if (values != null) await send('POST', '/manufacturers', reload, values);
    }

    Future<void> addRetailer(Future<void> Function() reload) async {
      final values = await showForm(context, 'Add a retailer', const [
        Field('name', 'Owner name'),
        _phone,
        Field('businessName', 'Business name'),
        Field('address', 'Address'),
        Field('outletKinds', 'What they run', type: FieldType.many, options: {
          'charging': 'Charging',
          'swapping': 'Battery swapping',
          'service': 'Service desk',
        }),
      ]);
      if (values != null) await send('POST', '/retailers', reload, values);
    }

    return PartnerPage(
      title: 'Super Admin',
      actions: [
        IconButton(
          tooltip: 'Approvals and payouts',
          icon: const Icon(Icons.verified_user_rounded),
          onPressed: () => openPartner(context, const AdminScreen()),
        ),
        IconButton(tooltip: 'Log out', icon: const Icon(Icons.logout_rounded), onPressed: onLogout),
      ],
      child: PartnerList<List<List<dynamic>>>(
        load: () async => [
          (await api.getJson('/api/admin/manufacturers'))['manufacturers'] as List,
          (await api.getJson('/api/admin/retailers'))['retailers'] as List,
        ],
        children: (context, data, reload) => [
          const Heading('Manufacturers'),
          if (data[0].isEmpty) const Note('None yet.'),
          for (final m in data[0])
            Panel(children: [
              Heading(m['name'] ?? 'No name'),
              Note(m['phone']),
              TextButton(
                onPressed: () async {
                  final sure = await confirmDialog(
                      context, 'Remove ${m['name'] ?? m['phone']}?', 'They lose the manufacturer console.', yes: 'Remove');
                  if (sure) await send('DELETE', '/manufacturers/${m['id']}', reload);
                },
                child: const Text('Remove'),
              ),
            ]),
          TextButton(onPressed: () => addManufacturer(reload), child: const Text('Add a manufacturer')),
          const Heading('Retailers'),
          if (data[1].isEmpty) const Note('None yet.'),
          for (final r in data[1])
            Panel(children: [
              Heading(r['businessName']),
              Note('${r['name'] ?? 'No name'} · ${r['phone']} · ${r['status']}'),
              if (r['status'] == 'verified')
                TextButton(
                  onPressed: () async {
                    final sure = await confirmDialog(
                        context, 'Suspend ${r['businessName']}?', 'You can restore it later.', yes: 'Suspend');
                    if (sure) await send('POST', '/retailers/${r['id']}/suspend', reload);
                  },
                  child: const Text('Suspend'),
                ),
              if (r['status'] == 'suspended')
                TextButton(
                  onPressed: () => send('POST', '/retailers/${r['id']}/restore', reload),
                  child: const Text('Restore'),
                ),
            ]),
          TextButton(onPressed: () => addRetailer(reload), child: const Text('Add a retailer')),
        ],
      ),
    );
  }
}
