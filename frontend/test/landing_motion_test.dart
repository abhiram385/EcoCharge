import 'dart:convert';

import 'package:ecocharge/care/care_store.dart';
import 'package:ecocharge/providers/auth_provider.dart';
import 'package:ecocharge/providers/session_provider.dart';
import 'package:ecocharge/providers/wallet_provider.dart';
import 'package:ecocharge/screens/auth/phone_entry_screen.dart';
import 'package:ecocharge/screens/hub/landing_hub_screen.dart';
import 'package:ecocharge/widgets/motion/pill_nav_bar.dart';
import 'package:ecocharge/widgets/motion/skeleton.dart';
import 'package:ecocharge/widgets/motion/squash_switch_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _token = 'ecocharge_auth_token';

/// Answers the dashboard; anything else (web fonts) is "not found".
MockClient _server({int status = 200}) => MockClient((req) async {
      if (req.url.path != '/api/dashboard') return http.Response('', 404);
      return http.Response(
          jsonEncode(status == 200 ? {'walletBalance': 250, 'vehicles': []} : {'error': 'nope'}), status);
    });

Widget _app(Widget home, {bool reduceMotion = false}) => MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AuthProvider()),
        ChangeNotifierProvider(create: (_) => SessionProvider()),
        ChangeNotifierProvider(create: (_) => WalletProvider()),
        ChangeNotifierProvider(create: (_) => CareStore()),
      ],
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
          child: child!,
        ),
        home: home,
      ),
    );

/// The app's backgrounds animate forever, so pumpAndSettle would never return.
Future<void> _wait(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({_token: 'abc'});
    final messenger = TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(const MethodChannel('razorpay_flutter'), (_) async => null);
    // Location switched off, so the page loads without it.
    messenger.setMockMethodCallHandler(const MethodChannel('flutter.baseflow.com/geolocator'),
        (call) async => call.method == 'checkPermission' ? 2 : false);
  });

  testWidgets('landing page logs out from its account menu, after asking', (tester) async {
    await http.runWithClient(() async {
      await tester.pumpWidget(_app(const LandingHubScreen()));
      await _wait(tester);
      expect(find.text('₹250.00'), findsOneWidget);

      await tester.tap(find.byTooltip('Account'));
      await _wait(tester);
      // The menu hangs below the button and lines up with its right edge.
      final button = tester.getRect(find.ancestor(of: find.byTooltip('Account'), matching: find.byType(IconButton)));
      final menu = tester.getRect(find.ancestor(of: find.text('Log out'), matching: find.byType(Column)).first);
      expect(menu.top, greaterThanOrEqualTo(button.bottom));
      expect(menu.right, closeTo(button.right, 5));

      await tester.tap(find.text('Log out'));
      await _wait(tester);
      await tester.tap(find.text('Cancel'));
      await _wait(tester);
      expect((await SharedPreferences.getInstance()).getString(_token), 'abc');

      await tester.tap(find.byTooltip('Account'));
      await _wait(tester);
      await tester.tap(find.text('Log out'));
      await _wait(tester);
      await tester.tap(find.widgetWithText(TextButton, 'Log out'));
      await _wait(tester);
      expect((await SharedPreferences.getInstance()).getString(_token), isNull);
      expect(find.byType(PhoneEntryScreen), findsOneWidget);
      expect(find.byType(LandingHubScreen), findsNothing);
    }, _server);
  });

  testWidgets('a failed load does not show a zero balance', (tester) async {
    await http.runWithClient(() async {
      await tester.pumpWidget(_app(const LandingHubScreen()));
      await _wait(tester);
      expect(find.text('₹0.00'), findsNothing);
      expect(find.text('—'), findsOneWidget);
      expect(find.byTooltip('Account'), findsOneWidget);
    }, () => _server(status: 500));
  });

  testWidgets('the pill slides to the tapped tab', (tester) async {
    var index = 0;
    await tester.pumpWidget(_app(StatefulBuilder(
      builder: (context, setState) => Scaffold(
        bottomNavigationBar: PillNavBar(
          currentIndex: index,
          onTap: (i) => setState(() => index = i),
          items: const [
            PillNavItem(Icons.map, Icons.map, 'One'),
            PillNavItem(Icons.history, Icons.history, 'Two'),
            PillNavItem(Icons.person, Icons.person, 'Three'),
          ],
        ),
      ),
    )));
    double pillX() => tester.getCenter(find.byKey(const ValueKey('nav-pill'))).dx;
    final start = pillX();
    expect(start, closeTo(tester.getCenter(find.text('One')).dx, 1));

    await tester.tap(find.text('Three'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final end = tester.getCenter(find.text('Three')).dx;
    expect(pillX(), greaterThan(start));
    expect(pillX(), lessThan(end)); // still travelling
    await _wait(tester);
    expect(pillX(), closeTo(end, 1));
  });

  testWidgets('the switch squashes while moving and settles round', (tester) async {
    var on = false;
    await tester.pumpWidget(_app(StatefulBuilder(
      builder: (context, setState) => Scaffold(
        body: SquashSwitchTile(value: on, onChanged: (v) => setState(() => on = v), title: const Text('Swap')),
      ),
    )));
    Size thumb() => tester.getSize(find.byKey(const ValueKey('switch-thumb')));
    expect(thumb(), const Size(22, 22));

    await tester.tap(find.text('Swap'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 130));
    expect(on, isTrue);
    expect(thumb().width, greaterThan(thumb().height));
    await _wait(tester);
    expect(thumb(), const Size(22, 22));
  });

  testWidgets('reduced motion switches without animating', (tester) async {
    var loading = true;
    late StateSetter update;
    await tester.pumpWidget(_app(
      StatefulBuilder(builder: (context, setState) {
        update = setState;
        return Scaffold(
          body: SkeletonHandoff(loading: loading, skeleton: const Text('waiting'), child: const Text('ready')),
        );
      }),
      reduceMotion: true,
    ));
    update(() => loading = false);
    await tester.pump();
    await tester.pump();
    expect(find.text('ready'), findsOneWidget);
    expect(find.text('waiting'), findsNothing);
  });
}
