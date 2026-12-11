import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart'
    show
        PointerDeviceKind,
        kLongPressTimeout,
        kSecondaryMouseButton,
        kTouchSlop;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'spelling.dart';
import 'spelling_web_menu.dart';

abstract final class InkColors {
  static const plum = Color(0xff543349),
      rose = Color(0xffa45e78),
      ink = Color(0xff322b30),
      muted = Color(0xff756d71),
      canvas = Color(0xfffaf8f6),
      surface = Color(0xfffffdfb),
      line = Color(0xffe7e0dd),
      pale = Color(0xfff4e8ed),
      sage = Color(0xff526b58);
}

TextStyle titleStyle(double size) => TextStyle(
  fontFamily: 'Fraunces',
  fontSize: size,
  color: InkColors.ink,
  fontWeight: FontWeight.w500,
  letterSpacing: -size * .036,
  height: 1.15,
);
ThemeData plannerTheme() {
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(10));
  final scheme =
      ColorScheme.fromSeed(
        seedColor: InkColors.plum,
        brightness: Brightness.light,
      ).copyWith(
        primary: InkColors.plum,
        onPrimary: Colors.white,
        surface: InkColors.surface,
        onSurface: InkColors.ink,
        outline: InkColors.line,
        primaryContainer: InkColors.pale,
      );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: 'DM Sans',
    scaffoldBackgroundColor: InkColors.canvas,
    dividerColor: InkColors.line,
    tooltipTheme: const TooltipThemeData(
      waitDuration: Duration(milliseconds: 400),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: shape,
        minimumSize: const Size(0, 44),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: shape,
        side: const BorderSide(color: InkColors.line),
        minimumSize: const Size(0, 42),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: InkColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      titleTextStyle: titleStyle(26),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: InkColors.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(9),
        borderSide: const BorderSide(color: InkColors.line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(9),
        borderSide: const BorderSide(color: InkColors.line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(9),
        borderSide: const BorderSide(color: InkColors.rose, width: 1.5),
      ),
    ),
  );
}

class FlowerMark extends StatelessWidget {
  const FlowerMark({super.key, this.size = 40, this.color = InkColors.plum});
  final double size;
  final Color color;
  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(painter: _FlowerPainter(color)),
  );
}

class _FlowerPainter extends CustomPainter {
  _FlowerPainter(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.translate(size.width / 2, size.height / 2);
    final scale = size.shortestSide / 44;
    canvas.scale(scale, scale);
    final brush = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.35
      ..strokeJoin = StrokeJoin.round;
    for (var i = 0; i < 8; i++) {
      canvas.drawPath(
        Path()
          ..moveTo(0, -3)
          ..cubicTo(-5, -7, -7, -15, -1.5, -19)
          ..quadraticBezierTo(0, -21, 1.5, -19)
          ..cubicTo(7, -15, 5, -7, 0, -3),
        brush,
      );
      canvas.rotate(math.pi / 4);
    }
    canvas.drawCircle(Offset.zero, 2.8, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_FlowerPainter old) => old.color != color;
}

/// Prose input with offline spelling marks and on-demand corrections.
class PlannerTextField extends StatefulWidget {
  const PlannerTextField({
    super.key,
    required this.controller,
    this.decoration,
    this.maxLines = 1,
    this.minLines,
    this.autofocus = false,
    this.onChanged,
    this.textInputAction,
    this.onSubmitted,
    this.focusNode,
    this.style,
    this.textCapitalization = TextCapitalization.sentences,
    this.maxLength,
  });
  final TextEditingController controller;
  final InputDecoration? decoration;
  final int? maxLines, minLines, maxLength;
  final bool autofocus;
  final ValueChanged<String>? onChanged, onSubmitted;
  final TextInputAction? textInputAction;
  final FocusNode? focusNode;
  final TextStyle? style;
  final TextCapitalization textCapitalization;
  @override
  State<PlannerTextField> createState() => _PlannerTextFieldState();
}

// Keep a single editing value (including the IME composition and selection)
// in the caller's controller. This adapter only changes how its text is drawn.
class _MarkedTextController extends TextEditingController {
  _MarkedTextController(this.source) {
    source.addListener(_sourceChanged);
  }
  final TextEditingController source;
  String checkedText = '';
  List<SuggestionSpan> marks = const [];

  @override
  TextEditingValue get value => source.value;
  @override
  set value(TextEditingValue v) => source.value = v;
  void _sourceChanged() => notifyListeners();
  void showMarks(String text, List<SuggestionSpan> spans) {
    checkedText = text;
    marks = spans;
    notifyListeners();
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final v = value;
    if (v.text != checkedText || marks.isEmpty) {
      return source.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }
    final ime =
        withComposing && v.isComposingRangeValid && !v.composing.isCollapsed
        ? v.composing
        : null;
    const spelling = TextStyle(
      decoration: TextDecoration.underline,
      decorationStyle: TextDecorationStyle.wavy,
      decorationColor: InkColors.rose,
    );
    const composing = TextStyle(decoration: TextDecoration.underline);
    final parts = <TextSpan>[];
    var end = 0;
    void add(TextRange r, TextStyle decoration) {
      if (r.start > end) {
        parts.add(TextSpan(text: v.text.substring(end, r.start)));
      }
      parts.add(TextSpan(text: r.textInside(v.text), style: decoration));
      end = r.end;
    }

    for (final mark in marks) {
      final r = mark.range;
      if (ime != null) {
        if (r.start < ime.end && r.end > ime.start) continue;
        if (end <= ime.start && ime.end <= r.start) add(ime, composing);
      }
      add(r, spelling);
    }
    if (ime != null && end <= ime.start) add(ime, composing);
    if (end < v.text.length) parts.add(TextSpan(text: v.text.substring(end)));
    return TextSpan(style: style, children: parts);
  }

  @override
  void dispose() {
    source.removeListener(_sourceChanged);
    super.dispose();
  }
}

class _PlannerTextFieldState extends State<PlannerTextField> {
  static const _service = WeddingSpelling();
  final _textKey = GlobalKey();
  static _PlannerTextFieldState? _webMenuOwner;
  OverlayEntry? _webMenu;
  int _webMenuRequest = 0;
  late _MarkedTextController _field;
  final _ignored = <String>{};
  Timer? _checkTimer, _pressTimer;
  String? _scheduled;
  Offset? _touchOrigin, _menuPoint;
  bool _keyboardMenu = false;
  EditableTextState? _menuOwner;
  (String, int, bool)? _lastLookup;
  Future<SuggestionSpan?>? _lookup;

  @override
  void initState() {
    super.initState();
    SpellingWebMenu.attach(_showWebContextMenu);
    _attachController();
  }

  void _attachController() {
    _field = _MarkedTextController(widget.controller);
    widget.controller.addListener(_schedule);
    _scheduled = null;
    _schedule();
  }

  @override
  void didUpdateWidget(PlannerTextField old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_schedule);
      _field.dispose();
      _ignored.clear();
      _lastLookup = null;
      _attachController();
    }
  }

  void _schedule() {
    final input = _field;
    final text = input.text;
    if (_scheduled == text) return;
    _scheduled = text;
    _dismissWebMenu();
    _checkTimer?.cancel();
    if (text.isEmpty) return;
    _checkTimer = Timer(const Duration(milliseconds: 350), () async {
      final spans = await _service.fetchSpellCheckSuggestions(
        const Locale('en'),
        text,
      );
      if (!mounted || !identical(_field, input) || text != input.text) return;
      input.showMarks(text, [
        for (final s in spans)
          if (!_ignored.contains(s.range.textInside(text).toLowerCase())) s,
      ]);
    });
  }

  @override
  void dispose() {
    SpellingWebMenu.detach(_showWebContextMenu);
    _dismissWebMenu();
    _checkTimer?.cancel();
    _pressTimer?.cancel();
    widget.controller.removeListener(_schedule);
    _field.dispose();
    super.dispose();
  }

  void _down(PointerDownEvent e) {
    _pressTimer?.cancel();
    _touchOrigin = null;
    _keyboardMenu = false;
    _menuPoint = null;
    if ((e.buttons & kSecondaryMouseButton) != 0) {
      // Windows/Linux normally toggle a visible toolbar off. A second
      // right-click should instead offer the newly targeted word.
      if (_menuOwner?.mounted == true) _menuOwner!.hideToolbar(false);
      _menuPoint = e.position;
    } else if (e.kind == PointerDeviceKind.touch ||
        e.kind == PointerDeviceKind.stylus) {
      final point = e.position;
      _touchOrigin = point;
      _pressTimer = Timer(kLongPressTimeout, () => _menuPoint = point);
    }
  }

  void _move(PointerMoveEvent e) {
    final origin = _touchOrigin;
    if (origin != null && (origin - e.position).distance > kTouchSlop) {
      _pressTimer?.cancel();
      _touchOrigin = null;
      _menuPoint = null;
    }
  }

  void _openAtCaret() {
    final field = FocusManager.instance.primaryFocus?.context
        ?.findAncestorStateOfType<EditableTextState>();
    if (field == null || !identical(field.widget.controller, _field)) return;
    _keyboardMenu = true;
    _menuPoint = null;
    _dismissWebMenu();
    field.hideToolbar(false);
    field.showToolbar();
  }

  void _dismissWebMenu() {
    _webMenuRequest++;
    if (_webMenu != null) HardwareKeyboard.instance.removeHandler(_webMenuKey);
    _webMenu?.remove();
    _webMenu?.dispose();
    _webMenu = null;
    if (_webMenuOwner == this) _webMenuOwner = null;
  }

  bool _webMenuKey(KeyEvent key) {
    if (key is KeyDownEvent && key.logicalKey == LogicalKeyboardKey.escape) {
      _dismissWebMenu();
      return true;
    }
    return false;
  }

  bool _showWebContextMenu(Offset point) {
    final delegate = _textKey.currentState;
    if (delegate is! TextSelectionGestureDetectorBuilderDelegate) return false;
    final field = (delegate as TextSelectionGestureDetectorBuilderDelegate)
        .editableTextKey
        .currentState;
    if (field == null || ModalRoute.of(context)?.isCurrent == false) {
      return false;
    }
    final render = field.renderEditable;
    if (!render.attached ||
        !render.hasSize ||
        !render.size.contains(render.globalToLocal(point))) {
      return false;
    }
    // This event comes from the browser's text input, which can consume the
    // Flutter pointer gesture even while the browser's own menu is disabled.
    _keyboardMenu = false;
    _menuPoint = point;
    render.handleSecondaryTapDown(TapDownDetails(globalPosition: point));
    final v = field.textEditingValue;
    final position = render.getPositionForPoint(point);
    final offset = _targetOffset(field, v.text);
    final selection = v.selection;
    final onSelection =
        selection.isValid &&
        !selection.isCollapsed &&
        offset != null &&
        offset >= selection.start &&
        offset < selection.end;
    if (!onSelection &&
        !(v.isComposingRangeValid && !v.composing.isCollapsed)) {
      final word = offset == null
          ? null
          : render.getWordBoundary(TextPosition(offset: offset));
      final next = word == null
          ? TextSelection.fromPosition(position)
          : TextSelection(baseOffset: word.start, extentOffset: word.end);
      field.userUpdateTextEditingValue(
        v.copyWith(selection: next),
        SelectionChangedCause.toolbar,
      );
    }
    if (!field.widget.focusNode.hasFocus) field.requestKeyboard();
    _webMenuOwner?._dismissWebMenu();
    _webMenuOwner = this;
    final request = ++_webMenuRequest;
    // The HTML input updates its selection after dispatching contextmenu.
    // Its Flutter selection overlay can then hide itself, even when
    // showToolbar() succeeds. Put this menu on its own overlay after selection
    // has settled, without tying its visibility to the HTML input's handles.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !field.mounted || request != _webMenuRequest) return;
      field.hideToolbar(false);
      final entry = OverlayEntry(
        builder: (overlayContext) => Stack(
          children: [
            Positioned.fill(
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: (_) => _dismissWebMenu(),
              ),
            ),
            TextFieldTapRegion(
              child: _menu(overlayContext, field, webPoint: point),
            ),
          ],
        ),
      );
      _webMenu = entry;
      Overlay.of(field.context, rootOverlay: true).insert(entry);
      HardwareKeyboard.instance.addHandler(_webMenuKey);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
    return true;
  }

  int? _targetOffset(EditableTextState field, String text, {Offset? webPoint}) {
    final point = webPoint ?? _menuPoint;
    if (point == null) {
      final selection = field.textEditingValue.selection;
      return _keyboardMenu && selection.isValid ? selection.start : null;
    }
    // getPositionForPoint yields an insertion position, which can be after
    // the clicked character or at the nearest line end in empty space.
    final render = field.renderEditable;
    final local = render.globalToLocal(point);
    if (!render.size.contains(local)) return null;
    final near = render.getPositionForPoint(point).offset;
    for (final i in [near, near - 1]) {
      if (i < 0 || i >= text.length) continue;
      final boxes = render.getBoxesForSelection(
        TextSelection(baseOffset: i, extentOffset: i + 1),
      );
      if (boxes.any((box) => box.toRect().contains(local))) return i;
    }
    return null;
  }

  Widget _menu(
    BuildContext context,
    EditableTextState field, {
    Offset? webPoint,
  }) {
    _menuOwner = field;
    final input = _field;
    final text = input.text;
    final offset = _targetOffset(field, text, webPoint: webPoint);
    final normal = field.contextMenuButtonItems;
    final selection = field.textEditingValue.selection;
    final anchors = webPoint != null
        ? TextSelectionToolbarAnchors(primaryAnchor: webPoint)
        : _keyboardMenu && selection.isValid
        ? TextSelectionToolbarAnchors(
            primaryAnchor: field.renderEditable.localToGlobal(
              field.renderEditable
                  .getLocalRectForCaret(selection.extent)
                  .bottomLeft,
            ),
          )
        : field.contextMenuAnchors;
    Widget toolbar(List<ContextMenuButtonItem> items) =>
        AdaptiveTextSelectionToolbar.buttonItems(
          anchors: anchors,
          buttonItems: webPoint != null
              ? [
                  for (final item in items)
                    item.copyWith(
                      onPressed: () {
                        _dismissWebMenu();
                        item.onPressed?.call();
                      },
                    ),
                ]
              : items,
        );
    if (offset == null) return toolbar(normal);
    final afterWord = _keyboardMenu && selection.isCollapsed && offset > 0;
    final lookupKey = (text, offset, afterWord);
    if (_lastLookup != lookupKey) {
      _lastLookup = lookupKey;
      _lookup = _service.suggestionAt(text, offset).then((hit) {
        // A keyboard caret just after a word (before a space or punctuation)
        // still targets that word. A mouse click in empty space never does.
        if (hit == null && afterWord) {
          return _service.suggestionAt(text, offset - 1);
        }
        return hit;
      });
    }
    return FutureBuilder<SuggestionSpan?>(
      key: ValueKey(lookupKey),
      future: _lookup,
      builder: (context, snapshot) {
        final span = snapshot.data;
        bool isCurrent() =>
            mounted &&
            field.mounted &&
            identical(input, _field) &&
            input.text == text;
        if (span == null || !isCurrent()) return toolbar(normal);
        if (_keyboardMenu &&
            !selection.isCollapsed &&
            selection.end > span.range.end) {
          return toolbar(normal);
        }
        final word = span.range.textInside(text).toLowerCase();
        bool isComposing() {
          final c = input.value.composing;
          return input.value.isComposingRangeValid &&
              !c.isCollapsed &&
              c.start < span.range.end &&
              c.end > span.range.start;
        }

        if (_ignored.contains(word) || isComposing()) return toolbar(normal);
        return toolbar([
          for (final correction in span.suggestions)
            ContextMenuButtonItem(
              label: correction,
              onPressed: () {
                if (field.mounted) field.hideToolbar();
                if (!isCurrent() || isComposing()) return;
                field.userUpdateTextEditingValue(
                  input.value
                      .replaced(span.range, correction)
                      .copyWith(
                        selection: TextSelection.collapsed(
                          offset: span.range.start + correction.length,
                        ),
                      ),
                  SelectionChangedCause.toolbar,
                );
              },
            ),
          ContextMenuButtonItem(
            label: 'Ignore spelling',
            onPressed: () {
              if (field.mounted) field.hideToolbar();
              if (!isCurrent()) return;
              _ignored.add(word);
              // The dictionary request may still be pending on a newly typed word.
              if (input.checkedText == text) {
                input.showMarks(
                  text,
                  input.marks
                      .where(
                        (s) => !_ignored.contains(
                          s.range.textInside(text).toLowerCase(),
                        ),
                      )
                      .toList(),
                );
              }
            },
          ),
          ...normal,
        ]);
      },
    );
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.f10, shift: true): _openAtCaret,
      const SingleActivator(LogicalKeyboardKey.contextMenu): _openAtCaret,
    },
    child: Listener(
      onPointerDown: _down,
      onPointerMove: _move,
      onPointerUp: (_) => _pressTimer?.cancel(),
      onPointerCancel: (_) {
        _pressTimer?.cancel();
        _menuPoint = null;
      },
      child: TextField(
        key: _textKey,
        controller: _field,
        decoration: widget.decoration,
        minLines: widget.minLines,
        maxLines: widget.maxLines,
        maxLength: widget.maxLength,
        autofocus: widget.autofocus,
        onChanged: widget.onChanged,
        onSubmitted: widget.onSubmitted,
        focusNode: widget.focusNode,
        style: widget.style,
        textInputAction: widget.textInputAction,
        textCapitalization: widget.textCapitalization,
        autocorrect: false,
        enableSuggestions: false,
        enableInlinePrediction: false,
        spellCheckConfiguration: const SpellCheckConfiguration.disabled(),
        contextMenuBuilder: _menu,
      ),
    ),
  );
}
