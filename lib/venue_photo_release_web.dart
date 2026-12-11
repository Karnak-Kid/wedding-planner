import 'dart:js_interop';

@JS('URL.revokeObjectURL')
external void _revoke(JSString url);

/// file_selector_web creates a temporary object URL for every local selection.
void releasePickedPhoto(String path) {
  if (path.startsWith('blob:')) _revoke(path.toJS);
}
