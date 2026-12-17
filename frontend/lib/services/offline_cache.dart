import 'package:shared_preferences/shared_preferences.dart';

/// The last good answer to each read request, kept on the device so the app
/// still has something to show without a connection. Belongs to whoever is
/// signed in: it is wiped on every login and logout.
class OfflineCache {
  static const _prefix = 'offline_cache:';

  Future<String?> read(String key) async =>
      (await SharedPreferences.getInstance()).getString('$_prefix$key');

  Future<void> write(String key, String body) async =>
      (await SharedPreferences.getInstance()).setString('$_prefix$key', body);

  Future<void> remove(String key) async =>
      (await SharedPreferences.getInstance()).remove('$_prefix$key');

  Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    for (final key in prefs.getKeys().where((k) => k.startsWith(_prefix)).toList()) {
      await prefs.remove(key);
    }
  }
}
