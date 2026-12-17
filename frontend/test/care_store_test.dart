import 'package:ecocharge/care/care_models.dart';
import 'package:ecocharge/care/care_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('a stop-safely alert opens a ticket by itself', () async {
    final store = CareStore();
    await store.load('u1');
    await store.raiseAlert('v1', AlertGrade.stopSafely);

    expect(store.ticketsFor('v1'), hasLength(1));
    expect(store.alertsFor('v1').single.ticketId, store.ticketsFor('v1').single.id);
  });

  test('a service-soon alert opens one ticket only when asked', () async {
    final store = CareStore();
    await store.load('u1');
    await store.raiseAlert('v1', AlertGrade.serviceSoon);
    expect(store.ticketsFor('v1'), isEmpty);

    final id = store.alertsFor('v1').single.id;
    await store.openTicketForAlert(id);
    await store.openTicketForAlert(id);

    expect(store.ticketsFor('v1'), hasLength(1));
    expect(store.unacknowledgedCount, 0);
  });

  test('saved data comes back, and only for the same user', () async {
    final first = CareStore();
    await first.load('u1');
    await first.openTicket('v1', 'Range has dropped');
    await first.openTicket('v1', '   ');

    final again = CareStore();
    await again.load('u1');
    expect(again.ticketsFor('v1').single.description, 'Range has dropped');

    await again.load('u2');
    expect(again.ticketsFor('v1'), isEmpty);
  });
}
