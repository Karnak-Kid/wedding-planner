import 'package:everafter/design.dart';
import 'package:everafter/features/guests_page.dart';
import 'package:everafter/planner.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

WeddingGuest _guest(
  String id,
  String name, [
  GuestSide side = GuestSide.bride,
]) => WeddingGuest(id: id, name: name, side: side);

Future<void> _open(WidgetTester tester, PlannerStore store, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: plannerTheme(),
      home: Scaffold(body: GuestsPage(store: store)),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _name(String id, String name) =>
    find.descendant(of: find.byKey(ValueKey(id)), matching: find.text(name));

Finder _grip(String id) => find.descendant(
  of: find.byKey(ValueKey(id)),
  matching: find.byIcon(Icons.drag_indicator_rounded),
);

Future<void> _drop(
  WidgetTester tester,
  Finder from,
  Finder target,
  PointerDeviceKind kind, {
  bool down = true,
  Duration? waitBeforeMoving,
}) async {
  expect(from.hitTestable(), findsOneWidget);
  expect(target.hitTestable(), findsOneWidget);
  final start = tester.getCenter(from);
  final end = Offset(start.dx, tester.getCenter(target).dy + (down ? 18 : -18));
  final gesture = await tester.startGesture(start, kind: kind);
  if (waitBeforeMoving != null) await tester.pump(waitBeforeMoving);
  // Cross the touch slop on the first move, before advancing the test clock.
  final firstMove = start + Offset(0, down ? 24 : -24);
  await gesture.moveTo(firstMove);
  await tester.pump();
  for (var i = 1; i <= 6; i++) {
    await gesture.moveTo(Offset.lerp(firstMove, end, i / 6)!);
    await tester.pump(const Duration(milliseconds: 40));
  }
  await gesture.up();
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('dragging a grip to the viewport edge scrolls a long column', (
    tester,
  ) async {
    final store = PlannerStore()
      ..importGuests([
        _guest('solo', 'Solo'),
        for (var i = 0; i < 80; i++)
          _guest(
            'g$i',
            'Groom ${i.toString().padLeft(2, '0')}',
            GuestSide.groom,
          ),
      ]);
    await _open(tester, store, const Size(1100, 760));
    final initial = tester.getCenter(_grip('g1'));
    final scrollable = find
        .ancestor(
          of: _name('g1', 'Groom 01'),
          matching: find.byType(Scrollable),
        )
        .first;
    final scroll = tester.state<ScrollableState>(scrollable).position;
    final gesture = await tester.startGesture(
      initial,
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(const Offset(0, 24));
    await tester.pump();
    await gesture.moveTo(Offset(initial.dx, 756));
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(scroll.pixels, greaterThan(100));
    await gesture.moveTo(Offset(initial.dx, 700));
    await tester.pump(const Duration(milliseconds: 100));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(
      store.orderedGuests(GuestSide.groom).indexWhere((g) => g.id == 'g1'),
      greaterThan(4),
    );
    expect(store.orderedGuests(GuestSide.bride).single.id, 'solo');
    expect(tester.takeException(), isNull);
  });
  for (final kind in [PointerDeviceKind.mouse, PointerDeviceKind.touch]) {
    testWidgets(
      'the grip reorders immediately by $kind and row clicks still edit',
      (tester) async {
        final store = PlannerStore()
          ..importGuests([
            _guest('a1', 'Alex'),
            _guest('a2', 'Alex'),
            _guest('c', 'Charlie'),
            _guest('g', 'Groom guest', GuestSide.groom),
          ]);
        await _open(
          tester,
          store,
          kind == PointerDeviceKind.mouse
              ? const Size(1200, 950)
              : const Size(390, 900),
        );
        if (kind == PointerDeviceKind.touch) {
          await tester.drag(
            find.byType(CustomScrollView),
            const Offset(0, -410),
          );
          await tester.pumpAndSettle();
        }
        await _drop(tester, _grip('a1'), _grip('c'), kind);
        expect(store.orderedGuests(GuestSide.bride).map((g) => g.id), [
          'a2',
          'c',
          'a1',
        ]);
        expect(store.orderedGuests(GuestSide.groom).single.id, 'g');
        expect(store.totalGuestCount, 4);
        expect(find.text('Edit guest'), findsNothing);
        await _drop(tester, _grip('a1'), _grip('a2'), kind, down: false);
        expect(store.orderedGuests(GuestSide.bride).map((g) => g.id), [
          'a1',
          'a2',
          'c',
        ]);
        final gripTap = await tester.startGesture(
          tester.getCenter(_grip('c')),
          kind: kind,
        );
        await gripTap.up();
        await tester.pumpAndSettle();
        expect(find.text('Edit guest'), findsNothing);
        expect(store.orderedGuests(GuestSide.bride).map((g) => g.id), [
          'a1',
          'a2',
          'c',
        ]);
        final tap = await tester.startGesture(
          tester.getCenter(_name('c', 'Charlie')),
          kind: kind,
        );
        await tap.up();
        await tester.pumpAndSettle();
        expect(find.text('Edit guest'), findsOneWidget);
      },
    );
    testWidgets(
      'long drags on the name, companion count or star cannot reorder by $kind',
      (tester) async {
        final store = PlannerStore()
          ..importGuests([
            const WeddingGuest(
              id: 'a',
              name: 'Ada',
              side: GuestSide.bride,
              additionalGuests: 2,
            ),
            _guest('b', 'Ben'),
            _guest('c', 'Cal'),
          ]);
        await _open(tester, store, const Size(1200, 950));
        for (final from in [
          _name('a', 'Ada'),
          _name('a', '+2'),
          find.bySemanticsLabel('Star Ada'),
        ]) {
          await _drop(
            tester,
            from,
            _name('c', 'Cal'),
            kind,
            waitBeforeMoving: const Duration(seconds: 1),
          );
          expect(store.orderedGuests(GuestSide.bride).map((g) => g.id), [
            'a',
            'b',
            'c',
          ]);
          expect(find.text('Edit guest'), findsNothing);
          expect(
            find.bySemanticsLabel('Likely to come, 0 guests'),
            findsOneWidget,
          );
        }
      },
    );
  }

  testWidgets('a touch swipe on a name still scrolls after a long press', (
    tester,
  ) async {
    final ids = List.generate(24, (i) => i.toString().padLeft(2, '0'));
    final store = PlannerStore()
      ..importGuests([for (final id in ids) _guest(id, 'Guest $id')]);
    await _open(tester, store, const Size(390, 950));
    final name = _name('00', 'Guest 00');
    expect(name.hitTestable(), findsOneWidget);
    final scroll = Scrollable.of(tester.element(name)).position;
    final initialScroll = scroll.pixels;
    final swipe = await tester.startGesture(tester.getCenter(name));
    await tester.pump(const Duration(seconds: 1));
    await swipe.moveBy(const Offset(0, -60));
    await tester.pump(const Duration(milliseconds: 16));
    await swipe.moveBy(const Offset(0, -100));
    await swipe.up();
    await tester.pumpAndSettle();
    expect(scroll.pixels, greaterThan(initialScroll));
    expect(store.orderedGuests(GuestSide.bride).map((g) => g.id), ids);
    expect(find.text('Edit guest'), findsNothing);
  });

  testWidgets('search reorder uses visible names as anchors', (tester) async {
    final store = PlannerStore()
      ..importGuests([
        _guest('a', 'Ada West'),
        _guest('b', 'Ben'),
        _guest('c', 'Cam West'),
        _guest('d', 'Dan'),
        _guest('e', 'Eli West'),
      ]);
    await _open(tester, store, const Size(1200, 950));
    await tester.enterText(find.byType(TextField), 'West');
    await tester.pumpAndSettle();
    await _drop(tester, _grip('a'), _grip('e'), PointerDeviceKind.mouse);
    expect(store.orderedGuests(GuestSide.bride).map((g) => g.id), [
      'b',
      'c',
      'd',
      'e',
      'a',
    ]);
    expect(find.text('Ben'), findsNothing);
    expect(store.totalGuestCount, 5);
  });

  testWidgets('keyboard can move the same focused guest repeatedly', (
    tester,
  ) async {
    final store = PlannerStore()
      ..importGuests([
        _guest('a', 'Ada'),
        _guest('b', 'Ben'),
        _guest('c', 'Cal'),
      ]);
    await _open(tester, store, const Size(1200, 950));
    Focus.of(tester.element(_name('a', 'Ada'))).requestFocus();
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(store.orderedGuests(GuestSide.bride).map((g) => g.id), [
      'b',
      'a',
      'c',
    ]);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    expect(store.orderedGuests(GuestSide.bride).map((g) => g.id), [
      'b',
      'c',
      'a',
    ]);
  });
}
