import 'dart:js_interop';

@JS('document')
external _EventTarget get _document;

extension type _EventTarget(JSObject _) implements JSObject {
  external void addEventListener(String type, JSFunction handler, bool capture);
  external void removeEventListener(
    String type,
    JSFunction handler,
    bool capture,
  );
}

extension type _ContextEvent(JSObject _) implements JSObject {
  external double get clientX;
  external double get clientY;
  external JSArray<JSObject> composedPath();
}

extension type _Element(JSObject _) implements JSObject {
  external String? get tagName;
  external _Rect getBoundingClientRect();
  external int get clientWidth;
  external int get clientHeight;
}

extension type _Rect(JSObject _) implements JSObject {
  external double get left;
  external double get top;
  external double get width;
  external double get height;
}

/// A focused field can be an HTML input while an unfocused field is painted
/// on the canvas. Route either contextmenu through the same field hit test.
void Function() listenForTextMenu(void Function(double, double) onMenu) {
  final listener = ((_ContextEvent event) {
    for (final node in event.composedPath().toDart) {
      final element = _Element(node);
      if (element.tagName?.toUpperCase() == 'FLUTTER-VIEW') {
        final rect = element.getBoundingClientRect();
        if (rect.width > 0 && rect.height > 0) {
          onMenu(
            (event.clientX - rect.left) * element.clientWidth / rect.width,
            (event.clientY - rect.top) * element.clientHeight / rect.height,
          );
        }
        return;
      }
    }
  }).toJS;
  _document.addEventListener('contextmenu', listener, true);
  return () => _document.removeEventListener('contextmenu', listener, true);
}
