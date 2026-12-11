import 'package:everafter/design.dart';
import 'package:everafter/spelling.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _note = 'Send teh weding menus.\nConfirm the weding date.';

Future<TextEditingController> _open(
  WidgetTester tester, {
  String text = '',
  ValueChanged<String>? onChanged,
}) async {
  final controller = TextEditingController(text: text);
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    MaterialApp(
      theme: plannerTheme(),
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 560,
            child: PlannerTextField(
              controller: controller,
              onChanged: onChanged,
              minLines: 3,
              maxLines: 6,
              decoration: const InputDecoration(labelText: 'Note'),
            ),
          ),
        ),
      ),
    ),
  );
  await _settle(tester);
  return controller;
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
  await tester.pumpAndSettle();
}

Offset _at(WidgetTester tester, int offset) {
  final editable = tester.state<EditableTextState>(find.byType(EditableText));
  final render = editable.renderEditable;
  final caret = render.getLocalRectForCaret(TextPosition(offset: offset));
  return render.localToGlobal(caret.center);
}

Future<void> _rightClick(WidgetTester tester, int offset) async {
  await tester.tapAt(
    _at(tester, offset),
    kind: PointerDeviceKind.mouse,
    buttons: kSecondaryMouseButton,
  );
  await _settle(tester);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await const WeddingSpelling().fetchSpellCheckSuggestions(
      const Locale('en'),
      'hello',
    );
  });

  testWidgets('all misspellings in an opened note are passively underlined', (
    tester,
  ) async {
    final controller = await _open(tester, text: _note);
    final render = tester
        .state<EditableTextState>(find.byType(EditableText))
        .renderEditable;
    final marked = <String>[];
    void visit(TextSpan span, TextStyle? inherited) {
      final style = inherited?.merge(span.style) ?? span.style;
      if (span.text != null &&
          style?.decoration?.contains(TextDecoration.underline) == true &&
          style?.decorationStyle == TextDecorationStyle.wavy) {
        marked.add(span.text!);
      }
      for (final child in span.children ?? const <InlineSpan>[]) {
        if (child is TextSpan) visit(child, style);
      }
    }

    visit(render.text! as TextSpan, null);
    expect(marked, ['teh', 'weding', 'weding']);
    expect(controller.text, _note);
    expect(find.text('the'), findsNothing);
    expect(find.text('wedding'), findsNothing);
  });

  testWidgets(
    'right-click corrects only the pointed occurrence and notifies once',
    (tester) async {
      final changes = <String>[];
      final controller = await _open(tester, onChanged: changes.add);
      await tester.enterText(find.byType(EditableText), _note);
      await _settle(tester);
      expect(
        tester.widget<TextField>(find.byType(TextField)).autocorrect,
        isFalse,
      );
      expect(find.text('wedding'), findsNothing);
      controller.selection = const TextSelection.collapsed(offset: 1);
      await tester.pump();
      changes.clear();

      final last = _note.lastIndexOf('weding');
      await _rightClick(tester, last + 2);
      expect(find.text('wedding'), findsOneWidget);
      expect(
        find.textContaining(
          RegExp(r'^(Cut|Copy|Select all)$', caseSensitive: false),
          findRichText: true,
        ),
        findsWidgets,
      );
      await tester.tap(find.text('wedding'));
      await _settle(tester);
      final expected = _note.replaceRange(
        last,
        last + 'weding'.length,
        'wedding',
      );
      expect(controller.text, expected);
      expect(changes, [expected]);
      expect(controller.selection.isCollapsed, isTrue);
      expect(controller.selection.extentOffset, last + 'wedding'.length);
      expect(find.text('wedding'), findsNothing);
      expect(tester.takeException(), isNull);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.windows,
      TargetPlatform.macOS,
      TargetPlatform.linux,
    }),
  );

  testWidgets(
    'a correct word gets normal editing actions even when a typo is nearby',
    (tester) async {
      const text = 'A weding menu';
      final controller = await _open(tester, text: text);
      await _rightClick(tester, text.indexOf('menu') + 2);
      expect(find.text('wedding'), findsNothing);
      expect(
        find.textContaining('Select all', findRichText: true),
        findsOneWidget,
      );
      expect(controller.text, text);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets('blank space beside a word has no spelling suggestions', (
    tester,
  ) async {
    const text = 'A weding';
    await _open(tester, text: text);
    final afterWord = _at(tester, text.length) + const Offset(55, 0);
    await tester.tapAt(
      afterWord,
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await _settle(tester);
    expect(find.text('wedding'), findsNothing);
    expect(find.text('Select all'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets(
    'a touch tap stays passive and a long press offers spelling corrections',
    (tester) async {
      final changes = <String>[];
      const text = 'A weding menu';
      final controller = await _open(
        tester,
        text: text,
        onChanged: changes.add,
      );
      final offset = text.indexOf('weding') + 2;
      await tester.tapAt(_at(tester, offset));
      await _settle(tester);
      expect(find.text('wedding'), findsNothing);
      expect(controller.text, text);
      await tester.longPressAt(_at(tester, offset));
      await _settle(tester);
      expect(find.text('wedding'), findsOneWidget);
      await tester.tap(find.text('wedding'));
      await _settle(tester);
      expect(controller.text, 'A wedding menu');
      expect(changes, ['A wedding menu']);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
    }),
  );

  testWidgets(
    'a correction cannot overwrite text changed after the menu opened',
    (tester) async {
      const initial = 'A weding menu';
      final changes = <String>[];
      final controller = await _open(
        tester,
        text: initial,
        onChanged: changes.add,
      );
      await _rightClick(tester, initial.indexOf('weding') + 2);
      expect(find.text('wedding'), findsOneWidget);
      controller.value = const TextEditingValue(
        text: 'A dinner menu',
        selection: TextSelection.collapsed(offset: 4),
      );
      await tester.pump();
      if (find.text('wedding').evaluate().isNotEmpty) {
        await tester.tap(find.text('wedding'));
      }
      await _settle(tester);
      expect(controller.text, 'A dinner menu');
      expect(changes, isEmpty);
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets('choosing a correction participates in the editor undo history', (
    tester,
  ) async {
    const initial = 'A weding menu';
    final controller = await _open(tester);
    await tester.enterText(find.byType(EditableText), initial);
    await _settle(tester);
    await _rightClick(tester, initial.indexOf('weding') + 2);
    await tester.tap(find.text('wedding'));
    await _settle(tester);
    expect(controller.text, 'A wedding menu');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await _settle(tester);
    expect(controller.text, initial);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets(
    'keyboard context menu opens at the caret and ignoring leaves text unchanged',
    (tester) async {
      final changes = <String>[];
      final controller = await _open(
        tester,
        text: _note,
        onChanged: changes.add,
      );
      await tester.showKeyboard(find.byType(EditableText));
      controller.selection = TextSelection.collapsed(
        offset: _note.indexOf('weding') + 2,
      );
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.f10);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await _settle(tester);
      expect(find.text('wedding'), findsOneWidget);
      await tester.tap(find.text('Ignore spelling'));
      await _settle(tester);
      await _rightClick(tester, _note.lastIndexOf('weding') + 2);
      expect(find.text('wedding'), findsNothing);
      expect(controller.text, _note);
      expect(changes, isEmpty);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets(
    'passive checks leave an in-progress keyboard composition alone',
    (tester) async {
      final changes = <String>[];
      final controller = await _open(tester, onChanged: changes.add);
      await tester.showKeyboard(find.byType(EditableText));
      const composing = TextEditingValue(
        text: 'A weding menu',
        selection: TextSelection.collapsed(offset: 5),
        composing: TextRange(start: 2, end: 8),
      );
      tester.testTextInput.updateEditingValue(composing);
      await _settle(tester);
      expect(controller.value, composing);
      expect(changes, [composing.text]);
      expect(find.text('wedding'), findsNothing);
    },
  );
}
