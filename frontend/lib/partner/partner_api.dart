import '../services/api_service.dart';

/// Calls under /api/partner and /api/admin. Reads fall back to the saved copy
/// when offline, like the rest of the app; writes never queue.
class PartnerApi {
  final ApiService _api = ApiService();

  Future<dynamic> get(String path, [Map<String, String>? query]) =>
      _api.getJson('/api/partner$path', query: query);

  Future<dynamic> post(String path, [Object? body]) =>
      _api.send('POST', '/api/partner$path', body: body ?? const {});

  Future<dynamic> patch(String path, Object body) => _api.send('PATCH', '/api/partner$path', body: body);

  Future<dynamic> delete(String path) => _api.send('DELETE', '/api/partner$path');

  Future<List<int>> download(String path, [Map<String, String>? query]) =>
      _api.download('/api/partner$path', query: query);

  Future<dynamic> adminGet(String path) => _api.getJson('/api/admin$path');

  Future<dynamic> adminPost(String path, [Object? body]) =>
      _api.send('POST', '/api/admin$path', body: body ?? const {});

  /// Asks for a one-time code; returns it only if the server is set to echo codes.
  Future<String?> requestStepUp() async =>
      (await _api.send('POST', '/api/auth/step-up', body: const {}))['devOtp'] as String?;

  Future<void> confirmStepUp(String code) => _api.send('POST', '/api/auth/step-up', body: {'code': code});
}
