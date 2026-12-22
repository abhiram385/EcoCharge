// The super admin console: a separate web app, not part of the customer app.
//   flutter build web -t lib/main_admin.dart -o build/admin
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'admin/admin_app.dart';
import 'partner/partner_provider.dart';
import 'providers/auth_provider.dart';

void main() {
  runApp(MultiProvider(
    providers: [
      ChangeNotifierProvider(create: (_) => AuthProvider()),
      ChangeNotifierProvider(create: (_) => PartnerProvider()),
    ],
    child: const AdminApp(),
  ));
}
