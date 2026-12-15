import 'dart:convert';
import 'dart:ui' show GestureSettings, SemanticsAction;

import 'package:everafter/design.dart';
import 'package:everafter/features/budget_page.dart';
import 'package:everafter/planner.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

Future<void> _open(WidgetTester tester, PlannerStore store, Size size) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: plannerTheme(),
      home: Scaffold(body: BudgetPage(store: store)),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _card(String id) => find.byKey(ValueKey(id));

Finder _grip(String id) => find.descendant(
  of: _card(id),
  matching: find.byIcon(Icons.drag_indicator_rounded),
);

List<String> _ids(PlannerStore store) => [for (final v in store.options) v.id];

void main() {
  const phones = TargetPlatformVariant({
    TargetPlatform.android,
    TargetPlatform.iOS,
  });

  testWidgets(
    'option toolbar stays below the photo and cancelling edits keeps the plan',
    (tester) async {
      final desktop = defaultTargetPlatform == TargetPlatform.macOS;
      if (!desktop) {
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      }
      final store = PlannerStore.sample()..selectOption('willow');
      final photo = base64Encode(img.encodeJpg(img.Image(width: 8, height: 8)));
      await store.setVenuePhoto('glass', photo);
      final before = store.exportJson();
      await _open(
        tester,
        store,
        desktop ? const Size(1200, 900) : const Size(320, 700),
      );
      await tester.ensureVisible(_card('glass'));
      await tester.pumpAndSettle();

      Rect bounds(Finder target) {
        expect(target.hitTestable(), findsOneWidget);
        return tester.getRect(target);
      }

      final camera = bounds(
        find.bySemanticsLabel('Change photo for The Glasshouse'),
      );
      final grip = bounds(find.bySemanticsLabel('Reorder The Glasshouse'));
      final editButton = find.bySemanticsLabel('Edit The Glasshouse');
      final edit = bounds(editButton);
      final menu = bounds(find.byTooltip('Manage The Glasshouse'));
      final name = tester.getRect(find.text('The Glasshouse'));
      expect(camera.bottom, lessThanOrEqualTo(name.top));
      for (final button in [grip, edit, menu]) {
        expect(button.top, greaterThanOrEqualTo(name.bottom));
      }
      expect(grip.right, lessThanOrEqualTo(edit.left));
      expect(edit.right, lessThanOrEqualTo(menu.left));

      await tester.tap(editButton);
      await tester.pumpAndSettle();
      final field = find.byType(TextField).first;
      expect(
        tester.widget<TextField>(field).controller!.text,
        'The Glasshouse',
      );
      expect(store.selectedOptionId, 'willow');
      await tester.enterText(field, 'Unsaved name');
      await tester.tap(
        defaultTargetPlatform == TargetPlatform.android
            ? find.byTooltip('Cancel')
            : find.text('Cancel'),
      );
      await tester.pumpAndSettle();
      expect(editButton.hitTestable(), findsOneWidget);
      expect(store.exportJson(), before);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.macOS,
      TargetPlatform.iOS,
      TargetPlatform.android,
    }),
  );

  testWidgets('drag across wrapped rows without switching the active costs', (
    tester,
  ) async {
    final store = PlannerStore.sample();
    store.saveOption(store.options.first.copyWith(id: 'copy'));
    store.selectOption('willow');
    final selected = store.selectedOption;
    await _open(tester, store, const Size(1200, 1100));
    expect(_grip('copy').hitTestable(), findsOneWidget);
    await tester.tap(_grip('glass'));
    await tester.pumpAndSettle();
    expect(store.selectedOption, same(selected));
    await tester.dragFrom(
      tester.getCenter(_grip('glass')),
      tester.getCenter(_card('copy')) - tester.getCenter(_grip('glass')),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(_ids(store), ['willow', 'seaside', 'copy', 'glass']);
    expect(store.selectedOption, same(selected));
    await tester.tap(_card('glass'));
    await tester.pumpAndSettle();
    expect(store.selectedOptionId, 'glass');
  }, variant: TargetPlatformVariant.all());

  testWidgets('Alt and arrow keys repeatedly move the same focused card', (
    tester,
  ) async {
    final store = PlannerStore.sample();
    await _open(tester, store, const Size(1200, 1000));
    final name = find.descendant(
      of: _card('seaside'),
      matching: find.text('Seaside Pavilion'),
    );
    Focus.of(tester.element(name)).requestFocus();
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    for (var i = 0; i < 2; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
    }
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    expect(_ids(store), ['seaside', 'glass', 'willow']);
    expect(store.selectedOptionId, 'glass');
  }, variant: TargetPlatformVariant.desktop());

  testWidgets('the grip offers screen reader actions for valid positions', (
    tester,
  ) async {
    final store = PlannerStore.sample();
    await _open(tester, store, const Size(1200, 1000));
    final grip = find.bySemanticsLabel('Reorder Willow Estate');
    final node = tester.getSemantics(grip);
    expect(node.getSemanticsData().value, '2 of 3');
    node.owner!.performAction(node.id, SemanticsAction.decrease);
    await tester.pumpAndSettle();
    expect(_ids(store), ['willow', 'glass', 'seaside']);
    final data = tester.getSemantics(grip).getSemanticsData();
    expect(data.hasAction(SemanticsAction.decrease), isFalse);
    expect(data.hasAction(SemanticsAction.increase), isTrue);
    expect(store.selectedOptionId, 'glass');
  });

  testWidgets('dragging down scrolls to the last row and stops at the cards', (
    tester,
  ) async {
    final store = PlannerStore.sample();
    for (var i = 0; i < 9; i++) {
      store.saveOption(store.options.first.copyWith(id: 'copy$i'));
    }
    await _open(tester, store, const Size(1200, 800));
    final start = tester.getCenter(_grip('seaside'));
    final drag = await tester.startGesture(
      start,
      kind: PointerDeviceKind.mouse,
    );
    await drag.moveTo(Offset(start.dx, 790));
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(_card('copy8').hitTestable(), findsOneWidget);
    await drag.up();
    await tester.pumpAndSettle();
    expect(_ids(store).last, 'seaside');
    expect(store.selectedOptionId, 'glass');
  });

  testWidgets(
    'a cancelled drag or remote deletion does not move another card',
    (tester) async {
      final store = PlannerStore.sample();
      await _open(tester, store, const Size(1200, 1000));
      for (final deleted in [false, true]) {
        final drag = await tester.startGesture(
          tester.getCenter(_grip('glass')),
        );
        await drag.moveTo(tester.getCenter(_card('seaside')));
        await tester.pump();
        expect(_ids(store), ['glass', 'willow', 'seaside']);
        if (deleted) {
          store.deleteOption('glass');
          await tester.pump();
          await drag.up();
        } else {
          await drag.cancel();
        }
        await tester.pumpAndSettle();
        expect(_ids(store), [if (!deleted) 'glass', 'willow', 'seaside']);
      }
      store.deleteOption('willow');
      await tester.pumpAndSettle();
      expect(_grip('seaside'), findsNothing);
    },
  );

  testWidgets('holding the grip at the phone edge scrolls to the final card', (
    tester,
  ) async {
    final android = defaultTargetPlatform == TargetPlatform.android;
    if (android) {
      tester.view.gestureSettings = const GestureSettings(physicalTouchSlop: 8);
    }
    final store = PlannerStore.sample();
    await _open(tester, store, const Size(390, 844));
    final start = tester.getCenter(_grip('glass'));
    final drag = await tester.startGesture(start);
    // A gradual swipe can cross Android's scroll threshold before Flutter's
    // default drag threshold. The grip should still own the gesture.
    await drag.moveBy(Offset(android ? 10 : 24, 0));
    await tester.pump();
    await drag.moveTo(Offset(384, start.dy));
    for (var i = 0; i < 45; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(_card('seaside').hitTestable(), findsOneWidget);
    await drag.up();
    await tester.pumpAndSettle();
    expect(_ids(store), ['willow', 'seaside', 'glass']);
    expect(_card('glass').hitTestable(), findsOneWidget);
    expect(store.selectedOptionId, 'glass');
  }, variant: phones);

  testWidgets(
    'phone browsing survives remote moves and menu moves do not select',
    (tester) async {
      final store = PlannerStore.sample();
      await _open(tester, store, const Size(390, 844));
      await tester.drag(_card('glass'), const Offset(-220, 0));
      await tester.pumpAndSettle();
      expect(_card('willow').hitTestable(), findsOneWidget);
      store.reorderOption('glass', relativeToId: 'willow', after: true);
      await tester.pumpAndSettle();
      expect(_card('willow').hitTestable(), findsOneWidget);
      store.deleteOption('seaside');
      await tester.pumpAndSettle();
      expect(_card('willow').hitTestable(), findsOneWidget);
      await tester.tap(find.byTooltip('Manage Willow Estate'));
      await tester.pumpAndSettle();
      expect(find.text('Move earlier'), findsNothing);
      await tester.tap(find.text('Move later'));
      await tester.pumpAndSettle();
      expect(_ids(store), ['glass', 'willow']);
      expect(_card('willow').hitTestable(), findsOneWidget);
      expect(store.selectedOptionId, 'glass');
    },
    variant: phones,
  );
}
