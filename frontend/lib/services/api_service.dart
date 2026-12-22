import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'connectivity_service.dart';
import 'offline_cache.dart';

/// Thin wrapper around the EcoCharge REST API.
/// Change [baseUrl] to point at your deployed backend, or use
/// --dart-define=API_BASE_URL=https://your-api.example.com when building.
class ApiService {
  static const baseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://ecocharge-j8fp.onrender.com',
  );

  static const _tokenKey = 'ecocharge_auth_token';
  static const _refreshKey = 'ecocharge_refresh_token';
  static const _userKey = 'ecocharge_user';
  static final healthUrl = Uri.parse('$baseUrl/health');

  /// Called when the server no longer accepts this device, so the app can
  /// return to the sign-in screen.
  static void Function()? onSignedOut;

  final _cache = OfflineCache();
  ConnectivityService get _net => ConnectivityService.instance;

  // Plain SharedPreferences rather than an encrypted store: flutter_secure_storage's
  // first read was blocking app startup on some Android devices. The access token
  // lasts 15 minutes, and a lost phone's refresh token can be revoked.
  Future<String?> get _token async =>
      (await SharedPreferences.getInstance()).getString(_tokenKey);

  Future<void> saveToken(String token, [String? refreshToken]) async {
    await _cache.clear(); // never show one account's saved data to another
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_tokenKey, token);
    if (refreshToken != null) await prefs.setString(_refreshKey, refreshToken);
  }

  /// Signs this device out, here and (if it can be reached) on the server.
  Future<void> clearToken() async {
    final refreshToken = (await SharedPreferences.getInstance()).getString(_refreshKey);
    await _forgetSignIn();
    if (refreshToken != null) {
      unawaited(_raw('POST', _uri('/api/auth/logout'), await _headers(auth: false),
              jsonEncode({'refreshToken': refreshToken}))
          .timeout(const Duration(seconds: 10))
          .then((_) {}, onError: (_) {}));
    }
  }

  Future<void> _forgetSignIn() async {
    await _cache.clear();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_tokenKey);
    await prefs.remove(_refreshKey);
    await prefs.remove(_userKey);
  }

  /// Who is signed in, kept so a restarted app still knows without a network.
  Future<Map<String, dynamic>?> get savedUser async {
    final raw = (await SharedPreferences.getInstance()).getString(_userKey);
    return raw == null ? null : jsonDecode(raw) as Map<String, dynamic>;
  }

  Future<bool> get isLoggedIn async => (await _token) != null;

  Future<Map<String, String>> _headers({bool auth = true}) async {
    final headers = {'Content-Type': 'application/json'};
    if (auth) {
      final token = await _token;
      if (token != null) headers['Authorization'] = 'Bearer $token';
    }
    return headers;
  }

  // ---------- Sending, with silent renewal ----------

  static Future<http.Response> _raw(String method, Uri uri, Map<String, String> headers, [String? body]) async {
    // A new client each time, as http.get does, so tests can stand one in.
    final client = http.Client();
    try {
      final request = http.Request(method, uri)..headers.addAll(headers);
      if (body != null) request.body = body;
      return await http.Response.fromStream(await client.send(request));
    } finally {
      client.close();
    }
  }

  /// Sends a request; if the access token has run out, renews it and resends.
  Future<http.Response> _call(String method, Uri uri, {String? body}) async {
    final headers = await _headers();
    final res = await _raw(method, uri, headers, body);
    if (res.statusCode != 401 || !headers.containsKey('Authorization')) return res;
    final token = await _renew();
    if (token == null) return res;
    return _raw(method, uri, {...headers, 'Authorization': 'Bearer $token'}, body);
  }

  static Future<String?>? _renewing;

  /// One renewal at a time, however many requests are waiting on it.
  Future<String?> _renew() => _renewing ??= _doRenew().whenComplete(() => _renewing = null);

  Future<String?> _doRenew() async {
    final prefs = await SharedPreferences.getInstance();
    final refreshToken = prefs.getString(_refreshKey);
    if (refreshToken != null) {
      final res = await _raw('POST', _uri('/api/auth/refresh'), await _headers(auth: false),
          jsonEncode({'refreshToken': refreshToken}));
      if (res.statusCode == 200) {
        final token = jsonDecode(res.body)['token'] as String;
        await prefs.setString(_tokenKey, token);
        return token;
      }
      // Only a clear refusal signs the user out; a server error does not.
      if (res.statusCode != 401) return null;
    }
    await _forgetSignIn();
    onSignedOut?.call();
    return null;
  }

  // ---------- For other API classes (partner, care) ----------

  Future<dynamic> getJson(String path, {Map<String, String>? query}) =>
      _read(path, query: query, cacheKey: query == null ? path : Uri(path: path, queryParameters: query).toString());

  Future<dynamic> send(String method, String path, {Object? body, List<String> invalidates = const []}) =>
      _write(() => _call(method, _uri(path), body: body == null ? null : jsonEncode(body)),
          invalidates: invalidates);

  /// A file (CSV), returned as bytes rather than decoded.
  Future<List<int>> download(String path, {Map<String, String>? query}) async {
    if (!_net.isOnline && !await _net.probe()) {
      throw OfflineException("You're offline. Exporting needs an internet connection.");
    }
    final res = await _call('GET', _uri(path, query));
    if (res.statusCode == 202) {
      // Too big to send now: the server is preparing it behind a link.
      throw ExportPending('$baseUrl${jsonDecode(res.body)['url']}');
    }
    if (res.statusCode != 200) {
      throw ApiException('Could not export the file', statusCode: res.statusCode);
    }
    return res.bodyBytes;
  }

  Uri _uri(String path, [Map<String, String>? query]) =>
      Uri.parse('$baseUrl$path').replace(queryParameters: query);

  Future<dynamic> _handle(http.Response res) {
    final body = res.body.isNotEmpty ? jsonDecode(res.body) : {};
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return Future.value(body);
    }
    final message = body is Map && body['error'] != null ? body['error'] : 'Something went wrong';
    throw ApiException(message, statusCode: res.statusCode, body: body is Map ? body : {});
  }

  // ---------- Offline handling ----------

  static bool _serverUnreachable(int status) => status == 502 || status == 503 || status == 504;

  /// A read. Saves each good answer, and falls back to the saved one when the
  /// server can't be reached. An error the server itself returns (say, an
  /// expired login) is passed on, never papered over with saved data.
  ///
  /// [cacheKey] defaults to the path, so "nearby" results are still found after
  /// the phone has moved a little.
  Future<dynamic> _read(String path, {Map<String, String>? query, String? cacheKey}) async {
    final key = cacheKey ?? path;
    var saved = await _cache.read(key);
    if (!_net.isOnline && saved != null) return jsonDecode(saved);

    try {
      // Wait less when there is something to fall back on. With nothing saved,
      // allow for the server waking from sleep.
      final res = await _call('GET', _uri(path, query))
          .timeout(Duration(seconds: saved != null ? 10 : 30));
      if (!_serverUnreachable(res.statusCode)) {
        final data = await _handle(res);
        _net.setOnline(true);
        // An "auto-stopped" notice is a one-off event, not something to replay.
        if (!(data is Map && data['autoStopped'] == true)) {
          await _cache.write(key, res.body);
        } else {
          await _cache.remove(key);
        }
        return data;
      }
    } on ApiException {
      rethrow;
    } catch (_) {
      // Network failure, timeout, or a non-JSON page such as a Wi-Fi sign-in.
    }
    unawaited(_net.probe());
    saved = await _cache.read(key);
    if (saved != null) return jsonDecode(saved);
    throw OfflineException("You're offline and there's no saved copy of this yet.");
  }

  /// A change (book, pay, start, stop). Never queued for later: acting on an
  /// old tap could charge money or start a session the user no longer wants.
  Future<dynamic> _write(Future<http.Response> Function() send, {List<String> invalidates = const []}) async {
    if (!_net.isOnline && !await _net.probe()) {
      throw OfflineException("You're offline. This needs an internet connection.");
    }
    final http.Response res;
    try {
      res = await send().timeout(const Duration(seconds: 60));
    } catch (_) {
      unawaited(_net.probe());
      throw OfflineException(
          "Lost the connection. Check whether this went through before trying again.");
    }
    final data = await _handle(res);
    for (final key in invalidates) {
      await _cache.remove(key);
    }
    return data;
  }

  // ---------- Auth ----------

  Future<Map<String, dynamic>> requestOtp(String phone) async {
    return await send('POST', '/api/auth/request-otp', body: {'phone': phone});
  }

  Future<Map<String, dynamic>> updateName(String name) async {
    final Map<String, dynamic> data = await send('PATCH', '/api/auth/me', body: {'name': name});
    await (await SharedPreferences.getInstance()).setString(_userKey, jsonEncode(data['user']));
    return data;
  }

  Future<Map<String, dynamic>> verifyOtp(String phone, String code, {String? name}) async {
    final Map<String, dynamic> data = await send('POST', '/api/auth/verify-otp', body: {
      'phone': phone,
      'code': code,
      if (name != null) 'name': name,
      'deviceLabel': kIsWeb ? 'Web browser' : '${defaultTargetPlatform.name} app',
    });
    await saveToken(data['token'], data['refreshToken']);
    await (await SharedPreferences.getInstance()).setString(_userKey, jsonEncode(data['user']));
    return data;
  }

  // ---------- Stations ----------

  Future<List<dynamic>> nearbyStations(double lat, double lng, {double radiusKm = 15}) async {
    final data = await _read('/api/stations/nearby', query: {
      'lat': lat.toString(),
      'lng': lng.toString(),
      'radiusKm': radiusKm.toString(),
    });
    return data['stations'];
  }

  Future<Map<String, dynamic>> stationDetail(String id) async {
    return await _read('/api/stations/$id');
  }

  // ---------- Vehicles ----------

  Future<List<dynamic>> getVehicles() async {
    final data = await _read('/api/vehicles');
    return data['vehicles'];
  }

  Future<Map<String, dynamic>> addVehicle({
    required String make,
    required String model,
    required String connectorType,
    required double batteryCapacityKwh,
    String? regNumber,
    bool isDefault = false,
    bool swapCapable = false,
  }) async {
    return await _write(() => _call('POST', _uri('/api/vehicles'), body: jsonEncode({
          'make': make,
          'model': model,
          'connectorType': connectorType,
          'batteryCapacityKwh': batteryCapacityKwh,
          'regNumber': regNumber,
          'isDefault': isDefault,
          'swapCapable': swapCapable,
        })), invalidates: ['/api/vehicles', '/api/dashboard']);
  }

  Future<void> deleteVehicle(String id) async {
    await _write(() => _call('DELETE', _uri('/api/vehicles/$id')), invalidates: ['/api/vehicles', '/api/dashboard']);
  }

  // ---------- Bookings ----------

  Future<Map<String, dynamic>> createBooking({
    required String stationId,
    required String connectorId,
    String? vehicleId,
    required DateTime slotStart,
    required DateTime slotEnd,
  }) async {
    return await _write(() => _call('POST', _uri('/api/bookings'), body: jsonEncode({
          'stationId': stationId,
          'connectorId': connectorId,
          'vehicleId': vehicleId,
          'slotStart': slotStart.toIso8601String(),
          'slotEnd': slotEnd.toIso8601String(),
        })), invalidates: ['/api/bookings']);
  }

  Future<List<dynamic>> getBookings() async {
    final data = await _read('/api/bookings');
    return data['bookings'];
  }

  Future<void> cancelBooking(String id) async {
    await _write(() => _call('POST', _uri('/api/bookings/$id/cancel')), invalidates: ['/api/bookings']);
  }

  // ---------- Charging sessions ----------

  Future<Map<String, dynamic>> startSession({
    required String stationId,
    required String connectorId,
    String? vehicleId,
    String? bookingId,
    int? autoStopPct,
  }) async {
    return await _write(() => _call('POST', _uri('/api/sessions/start'), body: jsonEncode({
          'stationId': stationId,
          'connectorId': connectorId,
          'vehicleId': vehicleId,
          'bookingId': bookingId,
          'autoStopPct': autoStopPct,
        })), invalidates: ['/api/sessions/active', '/api/sessions/history', '/api/wallet', '/api/dashboard', '/api/bookings']);
  }

  Future<Map<String, dynamic>> getActiveSession() async {
    return await _read('/api/sessions/active');
  }

  Future<Map<String, dynamic>> stopSession(String sessionId) async {
    return await _write(() => _call('POST', _uri('/api/sessions/$sessionId/stop')), invalidates: ['/api/sessions/active', '/api/sessions/history', '/api/wallet', '/api/dashboard']);
  }

  Future<Map<String, dynamic>> setAutoStop(String sessionId, int? autoStopPct) async {
    return await _write(() => _call('PATCH', _uri('/api/sessions/$sessionId/auto-stop'), body: jsonEncode({'autoStopPct': autoStopPct})), invalidates: ['/api/sessions/active']);
  }

  Future<List<dynamic>> getSessionHistory() async {
    final data = await _read('/api/sessions/history');
    return data['sessions'];
  }

  Future<List<int>> exportHistory() => download('/api/history/export');

  // ---------- Battery swap ----------

  Future<List<dynamic>> nearbySwapPoints(double lat, double lng, {double radiusKm = 15}) async {
    final data = await _read('/api/swap/nearby', query: {
      'lat': lat.toString(),
      'lng': lng.toString(),
      'radiusKm': radiusKm.toString(),
    });
    return data['swapPoints'];
  }

  Future<Map<String, dynamic>> swapPointDetail(String id) async {
    return await _read('/api/swap/$id');
  }

  Future<Map<String, dynamic>> redeemSwap(String swapPointId, String packId, {String? vehicleId}) async {
    return await _write(() => _call('POST', _uri('/api/swap/$swapPointId/redeem'), body: jsonEncode({'packId': packId, 'vehicleId': vehicleId})), invalidates: ['/api/swap/$swapPointId', '/api/swap/history/me', '/api/wallet', '/api/dashboard', '/api/vehicles']);
  }

  Future<List<dynamic>> swapHistory() async {
    final data = await _read('/api/swap/history/me');
    return data['swaps'];
  }

  Future<Map<String, dynamic>> updateVehicle(String id, {String? regNumber, int? batteryLevelPct, bool? isDefault}) async {
    return await _write(() => _call('PATCH', _uri('/api/vehicles/$id'), body: jsonEncode({'regNumber': regNumber, 'batteryLevelPct': batteryLevelPct, 'isDefault': isDefault})), invalidates: ['/api/vehicles', '/api/dashboard']);
  }

  // ---------- Dashboard ----------

  Future<Map<String, dynamic>> getDashboard({double? lat, double? lng}) async {
    final query = <String, String>{};
    if (lat != null) query['lat'] = lat.toString();
    if (lng != null) query['lng'] = lng.toString();
    return await _read('/api/dashboard', query: query);
  }

  // ---------- Device tracking (PoC) ----------

  /// Latest GPS fix for a tracking device, or null if it hasn't reported yet.
  Future<Map<String, dynamic>?> trackerLatest(String deviceId) async {
    try {
      final data = await _read('/api/tracker/$deviceId/latest');
      return data['position'] as Map<String, dynamic>;
    } on ApiException catch (e) {
      if (e.statusCode == 404) return null;
      rethrow;
    }
  }

  // ---------- Wallet ----------

  Future<Map<String, dynamic>> getWallet() async {
    return await _read('/api/wallet');
  }

  /// Step 1 of a top-up: opens a Razorpay order server-side. Nothing is
  /// credited yet — returns {orderId, amount, keyId} for the Checkout SDK.
  Future<Map<String, dynamic>> createTopupOrder(double amount) async {
    return await _write(() => _call('POST', _uri('/api/wallet/topup/order'), body: jsonEncode({'amount': amount})));
  }

  /// Step 2: hands the Checkout SDK's result to the backend, which verifies
  /// the payment signature before crediting the wallet.
  Future<Map<String, dynamic>> verifyTopup({
    required String orderId,
    required String paymentId,
    required String signature,
  }) async {
    // The money has already left the user's account, so note the payment first.
    // If the confirmation can't get through, confirmPendingTopups() resends it.
    final payment = jsonEncode({'orderId': orderId, 'paymentId': paymentId, 'signature': signature});
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_pendingKey, [...?prefs.getStringList(_pendingKey), payment]);
    return _sendTopup(payment);
  }

  static const _pendingKey = 'ecocharge_pending_topups';

  Future<Map<String, dynamic>> _sendTopup(String payment) async {
    final res = await _call('POST', _uri('/api/wallet/topup/verify'), body: payment)
        .timeout(const Duration(seconds: 60));
    final Map<String, dynamic> data;
    try {
      data = await _handle(res);
    } on ApiException catch (e) {
      if (e.statusCode == 400) await _forgetTopup(payment); // rejected for good
      rethrow;
    }
    await _forgetTopup(payment);
    await _cache.remove('/api/wallet');
    await _cache.remove('/api/dashboard');
    return data;
  }

  Future<void> _forgetTopup(String payment) async {
    final prefs = await SharedPreferences.getInstance();
    final left = [...?prefs.getStringList(_pendingKey)]..remove(payment);
    await prefs.setStringList(_pendingKey, left);
  }

  /// Resends any payment confirmation that didn't get through. Safe to repeat:
  /// the server credits each order only once.
  Future<void> confirmPendingTopups() async {
    if (!_net.isOnline) return;
    final prefs = await SharedPreferences.getInstance();
    for (final payment in [...?prefs.getStringList(_pendingKey)]) {
      try {
        await _sendTopup(payment);
      } catch (_) {
        // Stays saved for next time.
      }
    }
  }
}

/// A large export that will be ready at [url] shortly.
class ExportPending implements Exception {
  final String url;
  ExportPending(this.url);
}

class ApiException implements Exception {
  final String message;
  final int statusCode;
  final Map body;
  ApiException(this.message, {required this.statusCode, this.body = const {}});

  @override
  String toString() => message;
}

/// The server couldn't be reached and there was nothing saved to show instead.
class OfflineException extends ApiException {
  OfflineException(super.message) : super(statusCode: 0);
}
