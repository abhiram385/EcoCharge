import 'package:flutter/material.dart';

/// Marks DEV and UAT builds in a corner, so nobody mistakes one for the real
/// app. PROD builds, and builds made without APP_ENV, show nothing.
class EnvironmentRibbon extends StatelessWidget {
  static const buildEnvironment = String.fromEnvironment('APP_ENV');

  final String environment;
  final Widget child;
  const EnvironmentRibbon({super.key, this.environment = buildEnvironment, required this.child});

  @override
  Widget build(BuildContext context) {
    if (environment.isEmpty || environment == 'prod') return child;
    return Banner(
      message: environment.toUpperCase(),
      location: BannerLocation.topEnd,
      child: child,
    );
  }
}
