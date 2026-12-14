import 'dart:js_interop';

@JS('window.localStorage')
external _BrowserStorage get _storage;

extension type _BrowserStorage(JSObject _) implements JSObject {
  external JSString? getItem(JSString key);
  external void setItem(JSString key, JSString value);
}

const _key = 'studio.everafter.plan.v1';
Future<String?> loadPlan() async => _storage.getItem(_key.toJS)?.toDart;
Future<void> writePlan(String value) async =>
    _storage.setItem(_key.toJS, value.toJS);

Future<String?> readHostSetup() async => null;
