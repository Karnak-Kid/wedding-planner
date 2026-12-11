import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'spelling_web_events_stub.dart'
    if (dart.library.js_interop) 'spelling_web_events_web.dart';

/// Lets Flutter show spelling and clipboard actions while prose editors are open.
/// Outside the editor, the browser keeps its usual right-click menu.
abstract final class SpellingWebMenu {
  static final _fields = <bool Function(Offset)>[];
  static void Function()? _stopListener;
  static bool _changing = false;
  static bool _disabledHere = false;

  static void attach(bool Function(Offset) showMenu) {
    if (!kIsWeb) return;
    _fields.add(showMenu);
    _stopListener ??= listenForTextMenu((x, y) {
      for (final show in _fields.reversed.toList()) {
        if (show(Offset(x, y))) break;
      }
    });
    unawaited(_sync());
  }

  static void detach(bool Function(Offset) showMenu) {
    if (!kIsWeb) return;
    _fields.remove(showMenu);
    if (_fields.isEmpty) {
      _stopListener?.call();
      _stopListener = null;
    }
    unawaited(_sync());
  }

  static Future<void> _sync() async {
    if (_changing) return;
    _changing = true;
    try {
      // Recheck the live count after each platform call. A dialog may close
      // while disabling the browser menu, or another one may open during restore.
      while (true) {
        if (_fields.isNotEmpty && BrowserContextMenu.enabled) {
          await BrowserContextMenu.disableContextMenu();
          _disabledHere = true;
        } else if (_fields.isEmpty && _disabledHere) {
          await BrowserContextMenu.enableContextMenu();
          _disabledHere = false;
        } else {
          break;
        }
      }
    } on PlatformException catch (e) {
      debugPrint('Browser editing menu unavailable: ${e.code}');
    } on MissingPluginException {
      debugPrint('Browser editing menu unavailable.');
    } finally {
      _changing = false;
    }
  }
}
