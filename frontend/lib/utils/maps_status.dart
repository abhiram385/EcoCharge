/// Why Google Maps can't draw, or null when it can. Only the web build can
/// tell; on phones the native SDK reports key problems in its own logs.
library;

export 'maps_status_stub.dart' if (dart.library.js_interop) 'maps_status_web.dart';
