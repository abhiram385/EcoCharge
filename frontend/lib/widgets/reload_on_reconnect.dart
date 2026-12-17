import 'package:flutter/widgets.dart';
import '../services/connectivity_service.dart';

/// For screens that load data: calls [onReconnect] when the connection returns,
/// so saved data is replaced with fresh data without the user doing anything.
mixin ReloadOnReconnect<T extends StatefulWidget> on State<T> {
  int _seen = ConnectivityService.instance.reconnectCount;

  void onReconnect();

  void _check() {
    final count = ConnectivityService.instance.reconnectCount;
    if (count == _seen || !mounted) return;
    _seen = count;
    onReconnect();
  }

  @override
  void initState() {
    super.initState();
    ConnectivityService.instance.addListener(_check);
  }

  @override
  void dispose() {
    ConnectivityService.instance.removeListener(_check);
    super.dispose();
  }
}
