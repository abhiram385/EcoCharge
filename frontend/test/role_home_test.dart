import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:ecocharge/providers/auth_provider.dart';
import 'package:ecocharge/screens/auth/phone_entry_screen.dart';
import 'package:ecocharge/roles/app_role.dart';

void main() {
  testWidgets('login offers the three roles and fits a small phone', (tester) async {
    tester.view.physicalSize = const Size(360, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ChangeNotifierProvider(
      create: (_) => AuthProvider(),
      child: const MaterialApp(home: PhoneEntryScreen()),
    ));
    await tester.pump(const Duration(milliseconds: 500));
    for (final role in SignInRole.values) {
      expect(find.text(role.label), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });
}
