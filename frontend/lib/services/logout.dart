import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/auth_provider.dart';
import '../providers/session_provider.dart';
import '../providers/wallet_provider.dart';
import '../partner/partner_provider.dart';
import '../roles/app_role.dart';
import '../screens/auth/phone_entry_screen.dart';

/// Asks first (signing back in needs a new SMS code), then signs out, forgets
/// this account's data and returns to the sign-in screen.
Future<void> confirmAndLogout(BuildContext context) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: const Text('Log out?'),
      content: const Text("You'll need a new SMS code to sign back in."),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
        TextButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Log out')),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;

  final navigator = Navigator.of(context);
  final auth = context.read<AuthProvider>();
  context.read<SessionProvider>().reset();
  context.read<WalletProvider>().reset();
  context.read<PartnerProvider?>()?.reset();
  await auth.logout();
  await SignInRole.save(SignInRole.customer);
  navigator.pushAndRemoveUntil(
    MaterialPageRoute(builder: (_) => const PhoneEntryScreen()),
    (route) => false,
  );
}
