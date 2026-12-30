import 'dart:async';
import 'manufacturer/providers/manufacturer_provider.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'theme/app_theme.dart';
import 'providers/auth_provider.dart';
import 'providers/station_provider.dart';
import 'providers/session_provider.dart';
import 'providers/wallet_provider.dart';
import 'providers/swap_provider.dart';
import 'partner/partner_provider.dart';
import 'care/care_remote.dart';
import 'care/care_store.dart';
import 'screens/splash_screen.dart';
import 'screens/auth/phone_entry_screen.dart';
import 'services/api_service.dart';
import 'services/connectivity_service.dart';
import 'widgets/environment_ribbon.dart';
import 'widgets/offline_banner.dart';

final navigatorKey = GlobalKey<NavigatorState>();

/// The server has stopped accepting this device: forget what's loaded and ask
/// for a new SMS code.
void _returnToSignIn() {
  final context = navigatorKey.currentContext;
  if (context == null) return;
  context.read<SessionProvider>().reset();
  context.read<WalletProvider>().reset();
  context.read<PartnerProvider>().reset();
  context.read<AuthProvider>().logout();
  navigatorKey.currentState?.pushAndRemoveUntil(
    MaterialPageRoute(builder: (_) => const PhoneEntryScreen()),
    (route) => false,
  );
}

void main() {
  // Make build/runtime failures visible on screen instead of a blank freeze —
  // this app gets demoed on devices we can't attach a debugger to.
  ErrorWidget.builder = (FlutterErrorDetails details) => Material(
        color: const Color(0xFF0B1B2B),
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Text(
              'EcoCharge hit an error:\n\n${details.exceptionAsString()}\n\n${details.stack}',
              style: const TextStyle(color: Color(0xFFFFB4B4), fontSize: 12),
            ),
          ),
        ),
      );

  runZonedGuarded(() {
    FlutterError.onError = (details) {
      FlutterError.presentError(details);
      debugPrint('FlutterError: ${details.exceptionAsString()}');
    };
    WidgetsFlutterBinding.ensureInitialized();
    ConnectivityService.instance.start(ApiService.healthUrl);
    ApiService.onSignedOut = _returnToSignIn;
    runApp(const EcoChargeApp());
  }, (error, stack) {
    debugPrint('Uncaught zone error: $error\n$stack');
  });
}

class EcoChargeApp extends StatelessWidget {
  const EcoChargeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => ManufacturerProvider()),
        ChangeNotifierProvider(create: (_) => AuthProvider()),
        ChangeNotifierProvider(create: (_) => StationProvider()),
        ChangeNotifierProvider(create: (_) => SessionProvider()),
        ChangeNotifierProvider(create: (_) => WalletProvider()),
        ChangeNotifierProvider(create: (_) => SwapProvider()),
        ChangeNotifierProvider(create: (_) => PartnerProvider()),
        ChangeNotifierProvider(create: (_) => CareStore(remote: CareRemote())),
      ],
      child: MaterialApp(
        title: 'EcoCharge',
        navigatorKey: navigatorKey,
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        builder: (context, child) => EnvironmentRibbon(child: OfflineBanner(child: child!)),
        home: const SplashScreen(),
      ),
    );
  }
}
