// Renders every partner screen, at phone width, against responses recorded from
// the real backend: a layout crash or a misnamed field fails here.
import 'dart:convert';
import 'dart:io';

import 'package:ecocharge/care/care_store.dart';
import 'package:ecocharge/models/models.dart';
import 'package:ecocharge/models/outlet_info.dart';
import 'package:ecocharge/partner/partner_provider.dart';
import 'package:ecocharge/partner/screens/admin_screen.dart';
import 'package:ecocharge/partner/screens/apply_screen.dart';
import 'package:ecocharge/partner/screens/audit_screen.dart';
import 'package:ecocharge/partner/screens/earnings_screen.dart';
import 'package:ecocharge/partner/screens/live_screen.dart';
import 'package:ecocharge/partner/screens/outlets_screen.dart';
import 'package:ecocharge/partner/screens/partner_home_screen.dart';
import 'package:ecocharge/partner/screens/partner_ui.dart';
import 'package:ecocharge/partner/screens/reports_screen.dart';
import 'package:ecocharge/partner/screens/service_screens.dart';
import 'package:ecocharge/partner/screens/settings_screen.dart';
import 'package:ecocharge/partner/screens/stock_screen.dart';
import 'package:ecocharge/partner/screens/tariffs_screen.dart';
import 'package:ecocharge/partner/screens/team_screen.dart';
import 'package:ecocharge/screens/care/service_desk_screen.dart';
import 'package:ecocharge/screens/notifications/notifications_screen.dart';
import 'package:ecocharge/theme/app_theme.dart';
import 'package:ecocharge/widgets/outlet_extras.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

final Map<String, dynamic> _data =
    jsonDecode(File('test/fixtures/partner_api.json').readAsStringSync()) as Map<String, dynamic>;
String _id(String key) => _data['ids'][key] as String;

MockClient _server() => MockClient((req) async {
      final body = req.url.path.endsWith('/usage-heatmap') ? _data['heatmap'] : _data[req.url.path];
      if (body == null) return http.Response('', 404);
      return http.Response.bytes(utf8.encode(jsonEncode(body)), 200,
          headers: {'content-type': 'application/json; charset=utf-8'});
    });

Future<void> _wait(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _show(WidgetTester tester, Widget screen) async {
  tester.view.physicalSize = const Size(400, 3200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final partner = PartnerProvider();
  partner.load();
  await tester.pumpWidget(MultiProvider(
    providers: [
      ChangeNotifierProvider.value(value: partner),
      ChangeNotifierProvider(create: (_) => CareStore()),
    ],
    child: MaterialApp(theme: AppTheme.light, home: screen),
  ));
  await _wait(tester);
}

void _screen(String name, Widget Function() build, Pattern expected) {
  testWidgets(name, (tester) async {
    await http.runWithClient(() async {
      await _show(tester, build());
      expect(find.textContaining(expected), findsWidgets);
      expect(find.text('Try again'), findsNothing);
      expect(tester.takeException(), isNull);
      // Stops the screens that poll.
      await tester.pumpWidget(const SizedBox());
    }, _server);
  });
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({'ecocharge_auth_token': 'abc'}));

  _screen('home', () => const PartnerHomeScreen(), 'Live operations');
  _screen('outlets', () => const OutletsScreen(), 'Demo Station');
  _screen('team', () => const TeamScreen(), 'Demo Manager');
  _screen('live', () => LiveScreen(stationId: _id('station'), name: 'Demo Station'), 'Force stop');
  _screen('stock', () => StockScreen(swapPointId: _id('swapPoint'), name: 'Test Swap'), 'Refund');
  _screen('tariffs', () => const TariffsScreen(), 'Approve');
  _screen('money', () => const EarningsScreen(), 'Owed to you');
  _screen('activity log', () => const AuditScreen(), 'tariff propose');
  _screen('reports', () => const ReportsScreen(), 'takings');
  _screen('reviews', () => const ReviewsScreen(), 'Quick');
  _screen('problems', () => const IncidentsScreen(), 'Car parked');
  _screen('service desk queue', () => const DeskQueueScreen(), 'Range dropped');
  _screen('settings', () => const SettingsScreen(), 'Manager refunds');
  _screen('staff approvals', () => const AdminScreen(), 'New Co');
  _screen('apply', () => const ApplyScreen(), 'Start application');
  _screen('notifications', () => const NotificationsScreen(), 'Booking cancelled');
  _screen(
      'rider service desks',
      () => ServiceDeskScreen(
          vehicle: Vehicle.fromJson({
            'id': _id('vehicle'),
            'make': 'Tata',
            'model': 'Nexon',
            'connectorType': 'CCS2',
            'regNumber': 'TS 09 AB 1234',
            'batteryCapacityKwh': 40,
            'batteryLevelPct': 20,
          })),
      'Org Demo');
  _screen(
      'rider outlet extras',
      () => Scaffold(
            body: ListView(children: [
              OutletExtras(
                idKey: 'stationId',
                id: _id('station'),
                info: OutletInfo.fromJson(_data['/api/stations/${_id('station')}']['station']),
              ),
            ]),
          ),
      'Run by Org Demo');

  testWidgets('busy hours draws a grid', (tester) async {
    await http.runWithClient(() async {
      await _show(tester, const ReportsScreen());
      await tester.tap(find.text('Busy hours'));
      await _wait(tester);
      expect(find.text('Mon'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }, _server);
  });

  testWidgets('a guarded screen is not built for a role without the action', (tester) async {
    await http.runWithClient(() async {
      await _show(tester, PartnerGuard(action: 'nothing.at.all', builder: (_) => const EarningsScreen()));
      expect(find.text("You don't have access to this."), findsOneWidget);
      expect(find.textContaining('Owed to you'), findsNothing);
    }, _server);
  });
}
