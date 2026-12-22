import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import '../../providers/auth_provider.dart';
import '../../roles/role_home.dart';
import '../../theme/app_theme.dart';
import '../../widgets/aero/aero_background.dart';

/// Asked once, the first time an account without a name signs in.
class NameScreen extends StatefulWidget {
  const NameScreen({super.key});

  @override
  State<NameScreen> createState() => _NameScreenState();
}

class _NameScreenState extends State<NameScreen> {
  final _controller = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _controller.text.trim();
    if (name.isEmpty || _saving) return;
    setState(() => _saving = true);
    final auth = context.read<AuthProvider>();
    final ok = await auth.saveName(name);
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => roleHome()), (route) => false);
    } else {
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(auth.error ?? 'Could not save your name')));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: AeroBackground(
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const SizedBox(height: 32),
                Text('What should we call you?',
                    style: GoogleFonts.baloo2(color: AppColors.deepAzure, fontSize: 28, fontWeight: FontWeight.w800)),
                const SizedBox(height: 24),
                TextField(
                  controller: _controller,
                  autofocus: true,
                  maxLength: 60,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(labelText: 'Your name'),
                  onSubmitted: (_) => _save(),
                ),
                const SizedBox(height: 16),
                ElevatedButton(onPressed: _saving ? null : _save, child: const Text('Continue')),
              ]),
            ),
          ),
        ),
      );
}
