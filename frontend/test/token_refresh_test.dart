import 'dart:convert';

import 'package:ecocharge/services/api_service.dart';
import 'package:ecocharge/services/connectivity_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  var renewals = 0;
  var revoked = false;
  var signedOut = false;

  final server = MockClient((req) async {
    if (req.url.path == '/api/auth/refresh') {
      renewals++;
      return revoked
          ? http.Response(jsonEncode({'error': 'no'}), 401)
          : http.Response(jsonEncode({'token': 'new'}), 200);
    }
    if (req.headers['Authorization'] != 'Bearer new') {
      return http.Response(jsonEncode({'error': 'expired'}), 401);
    }
    return http.Response(jsonEncode({'balance': 5, 'transactions': []}), 200);
  });

  setUp(() {
    renewals = 0;
    revoked = false;
    signedOut = false;
    ConnectivityService.instance.reset();
    SharedPreferences.setMockInitialValues(
        {'ecocharge_auth_token': 'old', 'ecocharge_refresh_token': 'r'});
    ApiService.onSignedOut = () => signedOut = true;
  });

  test('an expired token is renewed once and the requests carry on', () async {
    await http.runWithClient(() async {
      final api = ApiService();
      final results = await Future.wait([api.getWallet(), api.getVehicles().catchError((_) => <dynamic>[])]);
      expect((results.first as Map)['balance'], 5);
      expect(renewals, 1);
      expect(signedOut, isFalse);
    }, () => server);
  });

  test('a refused renewal signs the device out', () async {
    revoked = true;
    await http.runWithClient(() async {
      await expectLater(ApiService().getWallet(), throwsA(isA<ApiException>()));
      expect(signedOut, isTrue);
      expect(await ApiService().isLoggedIn, isFalse);
    }, () => server);
  });
}
