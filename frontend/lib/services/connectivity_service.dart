import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;

/// Knows whether the EcoCharge server can be reached right now.
///
/// It pings the server rather than asking the phone about Wi-Fi or mobile data:
/// a connected network with no internet behind it is still offline to the app.
class ConnectivityService extends ChangeNotifier with WidgetsBindingObserver {
  ConnectivityService._();
  static final ConnectivityService instance = ConnectivityService._();

  static const onlineInterval = Duration(seconds: 10);
  static const offlineInterval = Duration(seconds: 5);
  static const probeTimeout = Duration(seconds: 8);

  Uri? _healthUrl;
  Timer? _timer;
  Future<bool>? _inFlight;
  bool _online = true;

  bool get isOnline => _online;

  /// Goes up by one each time the connection comes back, so screens can reload.
  int get reconnectCount => _reconnectCount;
  int _reconnectCount = 0;

  void start(Uri healthUrl) {
    _healthUrl = healthUrl;
    WidgetsBinding.instance.addObserver(this);
    probe();
  }

  /// Checks the server now. Concurrent callers share one request.
  Future<bool> probe() {
    final url = _healthUrl;
    if (url == null) return Future.value(_online);
    return _inFlight ??= _ping(url).whenComplete(() {
      _inFlight = null;
      _schedule();
    });
  }

  Future<bool> _ping(Uri url) async {
    var ok = false;
    try {
      final res = await http.get(url).timeout(probeTimeout);
      ok = res.statusCode == 200;
    } catch (_) {
      ok = false;
    }
    setOnline(ok);
    return ok;
  }

  void setOnline(bool value) {
    if (value == _online) return;
    _online = value;
    if (value) _reconnectCount++;
    notifyListeners();
  }

  void _schedule() {
    _timer?.cancel();
    if (_healthUrl == null) return;
    _timer = Timer(_online ? onlineInterval : offlineInterval, probe);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      probe();
    } else if (state == AppLifecycleState.paused) {
      _timer?.cancel();
    }
  }

  @visibleForTesting
  void reset() {
    _timer?.cancel();
    _healthUrl = null;
    _inFlight = null;
    _online = true;
    _reconnectCount = 0;
  }
}
