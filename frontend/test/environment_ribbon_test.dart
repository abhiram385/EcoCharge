import 'package:ecocharge/widgets/environment_ribbon.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> show(WidgetTester tester, String environment) => tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: EnvironmentRibbon(environment: environment, child: const Text('home')),
        ),
      );

  testWidgets('a UAT build is marked', (tester) async {
    await show(tester, 'uat');
    expect(tester.widget<Banner>(find.byType(Banner)).message, 'UAT');
    expect(find.text('home'), findsOneWidget);
  });

  testWidgets('PROD and unnamed builds are not', (tester) async {
    for (final environment in ['prod', '']) {
      await show(tester, environment);
      expect(find.byType(Banner), findsNothing);
      expect(find.text('home'), findsOneWidget);
    }
  });
}
