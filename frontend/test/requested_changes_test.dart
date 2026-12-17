import 'dart:convert';

import 'package:ecocharge/providers/wallet_provider.dart';
import 'package:ecocharge/screens/history/history_screen.dart';
import 'package:ecocharge/screens/wallet/wallet_screen.dart';
import 'package:ecocharge/utils/reg_number.dart';
import 'package:ecocharge/widgets/charge_target_picker.dart';
import 'package:ecocharge/widgets/plate_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The app's backgrounds animate forever, so pumpAndSettle would never return.
Future<void> _wait(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

MockClient _server(Map<String, Object> answers) => MockClient((req) async {
      final body = answers[req.url.path];
      if (body == null) return http.Response(jsonEncode({'error': 'nope'}), 500);
      return http.Response(jsonEncode(body), 200);
    });

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized()
        .defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('razorpay_flutter'), (_) async => null);
  });

  test('the default target is the next multiple of 10 above the current level', () {
    expect([0, 73, 79, 80, 81, 95, 100].map(defaultChargeTarget), [10, 80, 80, 90, 90, 100, 100]);
  });

  testWidgets('- and + move 1%, dragging moves in 5s, neither goes below the floor', (tester) async {
    var value = 80;
    final finished = <int>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(
          builder: (context, setState) => ChargeTargetPicker(
            value: value,
            min: 74,
            onChanged: (v) => setState(() => value = v),
            onChangeEnd: finished.add,
          ),
        ),
      ),
    ));

    await tester.tap(find.byTooltip('Increase by 1%'));
    await tester.pump();
    expect(value, 81);
    await tester.tap(find.byTooltip('Decrease by 1%'));
    await tester.pump();
    await tester.tap(find.byTooltip('Decrease by 1%'));
    await tester.pump();
    expect(value, 79);
    expect(finished, [81, 80, 79]);

    final slider = tester.getRect(find.byType(Slider));
    await tester.tapAt(Offset(slider.left + slider.width * 0.93, slider.center.dy));
    await tester.pump();
    expect(value % 5, 0);
    expect(value, greaterThanOrEqualTo(90));

    await tester.tapAt(Offset(slider.left + slider.width * 0.1, slider.center.dy));
    await tester.pump();
    expect(value, 74);
    expect(tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.remove_rounded)).onPressed, isNull);
  });

  test('number plates follow the Indian formats', () {
    expect(normalizeRegNumber('mp04ab1234'), 'MP 04 AB 1234');
    expect(normalizeRegNumber('DL-3-CAB-1234'), 'DL 03 CAB 1234');
    expect(normalizeRegNumber('22 bh 1234 aa'), '22 BH 1234 AA');
    for (final bad in ['', 'ABC', 'XX04AB1234', 'MP04AB123', 'MP04AB12345', 'MP041234']) {
      expect(normalizeRegNumber(bad), isNull, reason: bad);
    }
  });

  testWidgets('a plate may be left blank but not be wrong', (tester) async {
    String? result = 'untouched';
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showPlateDialog(context, title: 'Plate'),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    bool canSave() => tester.widget<TextButton>(find.widgetWithText(TextButton, 'Save')).onPressed != null;

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(canSave(), isTrue);

    await tester.enterText(find.byType(TextField), 'mp04');
    await tester.pump();
    expect(canSave(), isFalse);
    expect(find.textContaining('Use the format'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'mp04ab1234');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(result, 'MP 04 AB 1234');
  });

  testWidgets('wallet shows 10 recent entries and takes a typed amount', (tester) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final transactions = [
      for (var i = 0; i < 25; i++)
        {'id': '$i', 'type': 'charge_debit', 'amount': 10, 'createdAt': '2026-08-20T10:00:00.000Z'},
    ];
    await http.runWithClient(() async {
      await tester.pumpWidget(ChangeNotifierProvider(
        create: (_) => WalletProvider(),
        child: const MaterialApp(home: WalletScreen()),
      ));
      await _wait(tester);
      expect(find.text('Charging session'), findsNWidgets(10));

      await tester.tap(find.text('Add money'));
      await _wait(tester);
      await tester.enterText(find.byType(TextField), '0');
      await tester.pump();
      expect(find.textContaining('Enter from'), findsOneWidget);

      await tester.enterText(find.byType(TextField), '750');
      await tester.pump();
      expect(find.text('Add ₹750'), findsOneWidget);

      // Picking a preset replaces the typed amount, and the other way round.
      await tester.tap(find.text('₹500'));
      await tester.pump();
      expect(find.text('Add ₹500'), findsOneWidget);
    }, () => _server({'/api/wallet': {'balance': 100, 'transactions': transactions}}));
  });

  testWidgets('history still lists sessions when bookings fail to load', (tester) async {
    await http.runWithClient(() async {
      await tester.pumpWidget(const MaterialApp(home: HistoryScreen(isActive: true)));
      await _wait(tester);
      expect(find.text('Old Station'), findsOneWidget);

      await tester.tap(find.text('Bookings'));
      await _wait(tester);
      expect(find.text("Couldn't load your bookings"), findsOneWidget);
    },
        () => _server({
              '/api/sessions/history': {
                'sessions': [
                  {
                    'id': '1', 'stationId': 's', 'stationName': 'Old Station', 'connectorId': 'c', 'status': 'completed',
                    'startedAt': '2026-08-20T10:00:00.000Z', 'energyKwh': 5, 'cost': 90, 'batteryPct': 60,
                    'startBatteryPct': 40,
                  }
                ]
              },
            }));
  });
}
