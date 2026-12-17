import 'dart:convert';

import 'package:ecocharge/services/api_service.dart';
import 'package:ecocharge/services/connectivity_service.dart';
import 'package:ecocharge/widgets/offline_banner.dart';
import 'package:ecocharge/widgets/reload_on_reconnect.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A stand-in server that can be unplugged.
class FakeServer {
  bool up = true;
  int status = 200;
  double balance = 100;
  final requests = <String>[];

  Future<T> run<T>(Future<T> Function() body) => http.runWithClient(
        body,
        () => MockClient((req) async {
          if (!up) throw http.ClientException('no network');
          requests.add('${req.method} ${req.url.path}');
          if (status != 200) return http.Response(jsonEncode({'error': 'nope'}), status);
          return http.Response(jsonEncode({'balance': balance, 'transactions': []}), 200);
        }),
      );
}

class _Screen extends StatefulWidget {
  final VoidCallback onReload;
  const _Screen(this.onReload);
  @override
  State<_Screen> createState() => _ScreenState();
}

class _ScreenState extends State<_Screen> with ReloadOnReconnect {
  @override
  void onReconnect() => widget.onReload();
  @override
  Widget build(BuildContext context) => const Text('a screen');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final net = ConnectivityService.instance;
  late FakeServer server;
  late ApiService api;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    net.reset();
    server = FakeServer();
    api = ApiService();
  });
  tearDown(net.reset);

  void goOffline() {
    server.up = false;
    net.setOnline(false);
  }

  test('shows the saved answer when the network drops', () => server.run(() async {
        await api.getWallet();
        server.up = false;
        expect((await api.getWallet())['balance'], 100);
      }));

  test('says so when there is nothing saved', () => server.run(() async {
        server.up = false;
        await expectLater(api.getWallet(), throwsA(isA<OfflineException>()));
      }));

  test('does not hide an error from the server behind saved data', () => server.run(() async {
        await api.getWallet();
        server.status = 401;
        await expectLater(api.getWallet(),
            throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 401)));
      }));

  test('treats a gateway error as unreachable', () => server.run(() async {
        await api.getWallet();
        server.status = 503;
        expect((await api.getWallet())['balance'], 100);
      }));

  test('refuses changes while offline and sends nothing', () => server.run(() async {
        goOffline();
        await expectLater(api.createTopupOrder(50), throwsA(isA<OfflineException>()));
        await expectLater(api.stopSession('s1'), throwsA(isA<OfflineException>()));
        expect(server.requests, isEmpty);
      }));

  test('forgets saved data on logout and on login', () => server.run(() async {
        await api.getWallet();
        await api.clearToken();
        server.up = false;
        await expectLater(api.getWallet(), throwsA(isA<OfflineException>()));

        server.up = true;
        await api.getWallet();
        await api.saveToken('someone-else');
        server.up = false;
        await expectLater(api.getWallet(), throwsA(isA<OfflineException>()));
      }));

  test('notices the connection going and coming back', () => server.run(() async {
        net.start(ApiService.healthUrl);
        expect(await net.probe(), isTrue);
        server.up = false;
        expect(await net.probe(), isFalse);
        expect(net.isOnline, isFalse);
        server.up = true;
        expect(await net.probe(), isTrue);
        expect(net.reconnectCount, 1);
      }));

  test('resends a payment confirmation that did not get through', () => server.run(() async {
        server.up = false;
        await expectLater(
            api.verifyTopup(orderId: 'o1', paymentId: 'p1', signature: 's'), throwsA(anything));
        server.up = true;
        await api.confirmPendingTopups();
        await api.confirmPendingTopups();
        expect(server.requests, ['POST /api/wallet/topup/verify']);
      }));

  testWidgets('banner appears offline, and screens reload on reconnect', (tester) async {
    var reloads = 0;
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => OfflineBanner(child: child!),
      home: _Screen(() => reloads++),
    ));
    expect(find.textContaining('Offline mode'), findsNothing);

    net.setOnline(false);
    await tester.pump();
    expect(find.textContaining('Offline mode'), findsOneWidget);
    expect(find.text('a screen'), findsOneWidget);
    expect(reloads, 0);

    net.setOnline(true);
    await tester.pump();
    expect(find.textContaining('Offline mode'), findsNothing);
    expect(reloads, 1);
  });
}
