import 'package:shared_preferences/shared_preferences.dart';

/// Which of the three apps this sign-in opened. It only picks the screens;
/// the server checks what the account may actually do.
enum SignInRole {
  customer('Customer'),
  retailer('Retailer'),
  manufacturer('Manufacturer');

  const SignInRole(this.label);
  final String label;

  static const _key = 'sign_in_role';
  static SignInRole current = SignInRole.customer;

  static Future<void> save(SignInRole role) async {
    current = role;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, role.name);
  }

  static Future<void> restore() async {
    final prefs = await SharedPreferences.getInstance();
    final name = prefs.getString(_key);
    current = values.firstWhere((r) => r.name == name, orElse: () => customer);
  }
}
