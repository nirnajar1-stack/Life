import 'dart:js_interop';

@JS('lifeHealthCanListen')
external JSBoolean _canListen();
@JS('lifeHealthListen')
external JSPromise<JSString> _listen();
@JS('lifeHealthStopListening')
external void _stop();
@JS('lifeHealthCanScan')
external JSBoolean _canScan();
@JS('lifeHealthScan')
external JSPromise<JSString> _scan();
@JS('lifeHealthCanNotify')
external JSBoolean _canNotify();
@JS('lifeHealthAskNotify')
external JSPromise<JSBoolean> _askNotify();
@JS('lifeHealthNotify')
external JSPromise<JSBoolean> _notify(JSString key, JSString title, JSString body);

bool _safe(JSBoolean Function() check) {
  try {
    return check().toDart;
  } catch (_) {
    return false;
  }
}

/// Device capabilities used for logging. Results starting with '!' are errors.
class HealthDevice {
  const HealthDevice._();
  static bool get canListen => _safe(() => _canListen());
  static Future<String> listen() async => (await _listen().toDart).toDart;
  static void stopListening() => _stop();
  static bool get canScan => _safe(() => _canScan());
  static Future<String> scan() async => (await _scan().toDart).toDart;
  static bool get canNotify => _safe(() => _canNotify());
  static Future<bool> askNotify() async => (await _askNotify().toDart).toDart;
  static void notify(String key, String title, String body) =>
      _notify(key.toJS, title.toJS, body.toJS);
}
