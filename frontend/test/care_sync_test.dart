import 'package:ecocharge/care/care_models.dart';
import 'package:ecocharge/care/care_remote.dart';
import 'package:ecocharge/care/care_store.dart';
import 'package:ecocharge/providers/auth_provider.dart';
import 'package:ecocharge/screens/splash_screen.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Server extends CareRemote {
  final Map<String, ServiceTicket> saved = {};
  bool offline = false;

  @override
  Future<List<ServiceTicket>> tickets() async {
    if (offline) throw Exception('offline');
    return saved.values.toList();
  }

  @override
  Future<void> save(ServiceTicket ticket, {String? alertGrade, String? deskId}) async {
    saved[ticket.id] = ticket;
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('a ticket raised offline is sent once the server is reachable', () async {
    final server = _Server()..offline = true;
    final store = CareStore(remote: server);
    await store.load('rider');
    await store.openTicket('car', 'Rattle');
    await Future<void>.delayed(Duration.zero);
    expect(server.saved, isEmpty);
    expect(store.ticketsFor('car'), hasLength(1));

    server.offline = false;
    await store.sync();
    await store.sync();
    expect(server.saved.values.single.description, 'Rattle');
    expect(store.ticketsFor('car'), hasLength(1));
  });

  test("the desk's progress comes back to the phone", () async {
    final server = _Server();
    final store = CareStore(remote: server);
    await store.load('rider');
    await store.openTicket('car', 'Rattle');
    await store.sync();
    final sent = server.saved.values.single;
    server.saved[sent.id] = ServiceTicket(
      id: sent.id,
      vehicleId: sent.vehicleId,
      description: sent.description,
      openedAt: sent.openedAt,
      deskId: 'desk',
      deskNote: 'Booked for Monday',
      inProgress: true,
    );
    await store.sync();
    final mine = store.ticketsFor('car').single;
    expect([mine.inProgress, mine.deskNote], [true, 'Booked for Monday']);
  });

  test('tickets nobody can be named for never leave the phone', () async {
    final server = _Server();
    final store = CareStore(remote: server);
    await store.load('unknown');
    await store.openTicket('car', 'Rattle');
    await store.sync();
    expect(server.saved, isEmpty);
  });

  test('a restarted app still knows who is signed in, until they sign out', () async {
    SharedPreferences.setMockInitialValues({
      'ecocharge_auth_token': 'abc',
      'ecocharge_user': '{"id":"u1","phone":"+919800000000","name":"Ravi","walletBalance":5}',
    });
    final auth = AuthProvider();
    await auth.bootstrap();
    expect(auth.user?.id, 'u1');
    await auth.logout();
    await auth.bootstrap();
    expect(auth.user, isNull);
  });

  testWidgets('the loading screen restores who is signed in', (tester) async {
    SharedPreferences.setMockInitialValues({
      'ecocharge_auth_token': 'abc',
      'ecocharge_user': '{"id":"u1","phone":"+919800000000","name":"Ravi","walletBalance":5}',
    });
    final auth = AuthProvider();
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: auth,
      child: const MaterialApp(home: SplashScreen()),
    ));
    await tester.pump(const Duration(milliseconds: 100));
    expect(auth.user?.name, 'Ravi');
    // Leave before it moves on to the home screen.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });
}
