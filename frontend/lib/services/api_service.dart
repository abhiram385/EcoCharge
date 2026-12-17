import 'dart:async';
import 'dart:convert';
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
  static final healthUrl = Uri.parse('$baseUrl/health');

  final _cache = OfflineCache();
  ConnectivityService get _net => ConnectivityService.instance;

  // Plain SharedPreferences rather than an encrypted store: this is a
  // single-user demo app and a bearer JWT here isn't worth the reliability
  // cost — flutter_secure_storage's first read was blocking app startup on
  // some Android devices.
  Future<String?> get _token async =>
      (await SharedPreferences.getInstance()).getString(_tokenKey);

  Future<void> saveToken(String token) async {
    await _cache.clear(); // never show one account's saved data to another
    await (await SharedPreferences.getInstance()).setString(_tokenKey, token);
  }

  Future<void> clearToken() async {
    await _cache.clear();
    await (await SharedPreferences.getInstance()).remove(_tokenKey);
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
      final res = await http
          .get(_uri(path, query), headers: await _headers())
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
    final headers = await _headers(auth: false);
    return await _write(() => http.post(_uri('/api/auth/request-otp'),
        headers: headers, body: jsonEncode({'phone': phone})));
  }

  Future<Map<String, dynamic>> verifyOtp(String phone, String code, {String? name}) async {
    final headers = await _headers(auth: false);
    final data = await _write(() => http.post(
          _uri('/api/auth/verify-otp'),
          headers: headers,
          body: jsonEncode({'phone': phone, 'code': code, if (name != null) 'name': name}),
        ));
    await saveToken(data['token']);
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
    final headers = await _headers();
    return await _write(() => http.post(_uri('/api/vehicles'), headers: headers, body: jsonEncode({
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
    final headers = await _headers();
    await _write(() => http.delete(_uri('/api/vehicles/$id'), headers: headers), invalidates: ['/api/vehicles', '/api/dashboard']);
  }

  // ---------- Bookings ----------

  Future<Map<String, dynamic>> createBooking({
    required String stationId,
    required String connectorId,
    String? vehicleId,
    required DateTime slotStart,
    required DateTime slotEnd,
  }) async {
    final headers = await _headers();
    return await _write(() => http.post(_uri('/api/bookings'), headers: headers, body: jsonEncode({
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
    final headers = await _headers();
    await _write(() => http.post(_uri('/api/bookings/$id/cancel'), headers: headers), invalidates: ['/api/bookings']);
  }

  // ---------- Charging sessions ----------

  Future<Map<String, dynamic>> startSession({
    required String stationId,
    required String connectorId,
    String? vehicleId,
    String? bookingId,
    int? autoStopPct,
  }) async {
    final headers = await _headers();
    return await _write(() => http.post(_uri('/api/sessions/start'), headers: headers, body: jsonEncode({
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
    final headers = await _headers();
    return await _write(() => http.post(_uri('/api/sessions/$sessionId/stop'), headers: headers), invalidates: ['/api/sessions/active', '/api/sessions/history', '/api/wallet', '/api/dashboard']);
  }

  Future<Map<String, dynamic>> setAutoStop(String sessionId, int? autoStopPct) async {
    final headers = await _headers();
    return await _write(() => http.patch(_uri('/api/sessions/$sessionId/auto-stop'), headers: headers, body: jsonEncode({'autoStopPct': autoStopPct})), invalidates: ['/api/sessions/active']);
  }

  Future<List<dynamic>> getSessionHistory() async {
    final data = await _read('/api/sessions/history');
    return data['sessions'];
  }

  // Returns the raw CSV bytes rather than going through _handle(), which
  // assumes a JSON body.
  Future<List<int>> exportHistory() async {
    if (!_net.isOnline && !await _net.probe()) {
      throw OfflineException("You're offline. Exporting needs an internet connection.");
    }
    final res = await http.get(_uri('/api/history/export'), headers: await _headers());
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw ApiException('Could not export history', statusCode: res.statusCode);
    }
    return res.bodyBytes;
  }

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
    final headers = await _headers();
    return await _write(() => http.post(_uri('/api/swap/$swapPointId/redeem'), headers: headers, body: jsonEncode({'packId': packId, 'vehicleId': vehicleId})), invalidates: ['/api/swap/$swapPointId', '/api/swap/history/me', '/api/wallet', '/api/dashboard', '/api/vehicles']);
  }

  Future<List<dynamic>> swapHistory() async {
    final data = await _read('/api/swap/history/me');
    return data['swaps'];
  }

  Future<Map<String, dynamic>> updateVehicle(String id, {String? regNumber, int? batteryLevelPct, bool? isDefault}) async {
    final headers = await _headers();
    return await _write(() => http.patch(_uri('/api/vehicles/$id'), headers: headers, body: jsonEncode({'regNumber': regNumber, 'batteryLevelPct': batteryLevelPct, 'isDefault': isDefault})), invalidates: ['/api/vehicles', '/api/dashboard']);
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
    final headers = await _headers();
    return await _write(() => http.post(_uri('/api/wallet/topup/order'), headers: headers, body: jsonEncode({'amount': amount})));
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
    final res = await http
        .post(_uri('/api/wallet/topup/verify'), headers: await _headers(), body: payment)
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
