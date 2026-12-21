import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'care_models.dart';
import 'care_remote.dart';

/// Alerts and service tickets, kept separate for each signed-in user. Alerts
/// stay on this phone; tickets are also copied to the account when [remote] is
/// given, and catch up after being offline.
class CareStore extends ChangeNotifier {
  CareStore({this.remote});

  final CareRemote? remote;
  Future<void>? _running;
  bool _again = false;
  String? _userId;
  List<BatteryAlert> _alerts = [];
  List<ServiceTicket> _tickets = [];
  int _counter = 0;

  List<BatteryAlert> alertsFor(String vehicleId) =>
      _alerts.where((a) => a.vehicleId == vehicleId).toList();

  List<ServiceTicket> ticketsFor(String vehicleId) =>
      _tickets.where((t) => t.vehicleId == vehicleId).toList();

  int get unacknowledgedCount => _alerts.where((a) => !a.acknowledged).length;

  String get _key => 'care_v1_$_userId';

  Future<void> load(String userId) async {
    if (_userId == userId) return;
    final prefs = await SharedPreferences.getInstance();
    _userId = userId;
    _alerts = [];
    _tickets = [];
    final raw = prefs.getString(_key);
    if (raw != null) {
      try {
        final data = jsonDecode(raw) as Map<String, dynamic>;
        _alerts = (data['alerts'] as List)
            .map((a) => BatteryAlert.fromJson(a as Map<String, dynamic>))
            .toList();
        _tickets = (data['tickets'] as List)
            .map((t) => ServiceTicket.fromJson(t as Map<String, dynamic>))
            .toList();
      } catch (e) {
        debugPrint('Could not read saved care data: $e');
      }
    }
    notifyListeners();
    unawaited(sync());
  }

  /// Sends what the server hasn't got and takes in what the desk has changed.
  /// Asked again while one is running, it goes round once more afterwards.
  Future<void> sync() {
    final running = _running;
    if (running != null) {
      _again = true;
      return running;
    }
    return _running = () async {
      do {
        _again = false;
        await _syncOnce();
      } while (_again);
    }()
        .whenComplete(() => _running = null);
  }

  Future<void> _syncOnce() async {
    final remote = this.remote;
    final user = _userId;
    // 'unknown' is the shared bucket used when nobody can be named. It never
    // leaves the phone, or one person's tickets could land in another's account.
    if (remote == null || user == null || user == 'unknown') return;
    try {
      final server = {for (final t in await remote.tickets()) t.id: t};
      if (_userId != user) return;
      for (final local in List.of(_tickets)) {
        if (_userId != user) return;
        final theirs = server.remove(local.id);
        if (theirs == null || (local.closed && !theirs.closed)) {
          try {
            await remote.save(local, alertGrade: _gradeFor(local.id));
          } catch (e) {
            debugPrint('Ticket not sent yet: $e');
          }
        } else {
          final i = _tickets.indexWhere((t) => t.id == local.id);
          if (i >= 0 && _userId == user) _tickets[i] = theirs;
        }
      }
      if (_userId != user) return;
      _tickets.addAll(server.values.where((t) => !_tickets.any((mine) => mine.id == t.id)));
      _tickets.sort((a, b) => b.openedAt.compareTo(a.openedAt));
      await _persist();
    } catch (e) {
      debugPrint('Care tickets not synced: $e');
    }
  }

  String? _gradeFor(String ticketId) {
    for (final alert in _alerts) {
      if (alert.ticketId == ticketId) return alert.grade.name;
    }
    return null;
  }

  /// Sends one ticket to a service desk. Fails loudly, so the rider knows.
  Future<void> sendToDesk(String ticketId, String deskId) async {
    final ticket = _tickets.firstWhere((t) => t.id == ticketId);
    await remote!.save(ticket, alertGrade: _gradeFor(ticketId), deskId: deskId);
    await sync();
  }

  /// A "stop safely" alert opens its ticket straight away.
  Future<void> raiseAlert(String vehicleId, AlertGrade grade) async {
    var alert = BatteryAlert(
      id: _newId(),
      vehicleId: vehicleId,
      grade: grade,
      raisedAt: DateTime.now(),
    );
    if (grade == AlertGrade.stopSafely) {
      alert = alert.copyWith(ticketId: _addTicket(vehicleId, grade.title).id);
    }
    _alerts.insert(0, alert);
    await _save();
  }

  Future<void> acknowledge(String alertId) async {
    _alerts = [
      for (final a in _alerts) a.id == alertId ? a.copyWith(acknowledged: true) : a,
    ];
    await _save();
  }

  /// Does nothing if the alert already has a ticket.
  Future<void> openTicketForAlert(String alertId) async {
    final i = _alerts.indexWhere((a) => a.id == alertId);
    if (i < 0 || _alerts[i].ticketId != null) return;
    final alert = _alerts[i];
    final ticket = _addTicket(alert.vehicleId, alert.grade.title);
    _alerts[i] = alert.copyWith(ticketId: ticket.id, acknowledged: true);
    await _save();
  }

  Future<void> openTicket(String vehicleId, String description) async {
    final text = description.trim();
    if (text.isEmpty) return;
    _addTicket(vehicleId, text);
    await _save();
  }

  Future<void> closeTicket(String ticketId) async {
    _tickets = [for (final t in _tickets) t.id == ticketId ? t.close() : t];
    await _save();
  }

  ServiceTicket _addTicket(String vehicleId, String description) {
    final ticket = ServiceTicket(
      id: _newId(),
      vehicleId: vehicleId,
      description: description,
      openedAt: DateTime.now(),
    );
    _tickets.insert(0, ticket);
    return ticket;
  }

  String _newId() => '${DateTime.now().microsecondsSinceEpoch}-${_counter++}';

  Future<void> _save() async {
    await _persist();
    unawaited(sync());
  }

  Future<void> _persist() async {
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key,
      jsonEncode({
        'alerts': _alerts.map((a) => a.toJson()).toList(),
        'tickets': _tickets.map((t) => t.toJson()).toList(),
      }),
    );
  }
}
