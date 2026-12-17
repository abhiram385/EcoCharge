import 'dart:js_interop';

@JS('google')
external JSObject? get _google;

@JS('ecochargeMapsProblem')
external JSString? get _problem;

String? mapsProblem() {
  if (_google == null) return 'Google Maps did not load.';
  return _problem?.toDart;
}
