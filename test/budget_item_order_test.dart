import 'package:everafter/design.dart';
import 'package:everafter/features/budget_page.dart';
import 'package:everafter/planner.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<PlannerStore> _open(WidgetTester tester, {int count = 3}) async {
  final desktop = defaultTargetPlatform == TargetPlatform.macOS;
  tester.view.physicalSize = desktop
      ? const Size(1160, 850)
      : const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final store = PlannerStore.sample();
  final option = store.selectedOption!;
  final line = option.items.first.copyWith(id: '0', name: 'Dinner').withChoices(
    const [
      CostChoice(id: 'a', name: 'Buffet', amount: 50, perGuest: true),
      CostChoice(id: 'b', name: 'Plated', amount: 80, perGuest: true),
    ],
    'a',
  );
  store.saveOption(
    option.copyWith(
      items: [
        line,
        for (var i = 1; i < count; i++)
          option.items[1].copyWith(id: '$i', name: 'Fee $i'),
      ],
    ),
  );
  await tester.pumpWidget(
    MaterialApp(
      theme: plannerTheme(),
      home: Scaffold(body: BudgetPage(store: store)),
    ),
  );
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.text('Cost breakdown'));
  await tester.pumpAndSettle();
  return store;
}

Iterable<String> _order(PlannerStore store) =>
    store.selectedOption!.items.map((item) => item.id);

Finder _grip(String name) => find.bySemanticsLabel('Reorder $name');

Future<TestGesture> _drag(WidgetTester tester, Finder grip, Offset end) async {
  expect(grip.hitTestable(), findsOneWidget);
  final start = tester.getCenter(grip);
  final gesture = await tester.startGesture(
    start,
    kind: defaultTargetPlatform == TargetPlatform.macOS
        ? PointerDeviceKind.mouse
        : PointerDeviceKind.touch,
  );
  final first = start + Offset(0, start.dy < end.dy ? 24 : -24);
  await gesture.moveTo(first);
  await tester.pump();
  for (var i = 1; i <= 8; i++) {
    await gesture.moveTo(Offset.lerp(first, end, i / 8)!);
    await tester.pump(const Duration(milliseconds: 35));
  }
  return gesture;
}

void main() {
  const platforms = TargetPlatformVariant({
    TargetPlatform.macOS,
    TargetPlatform.iOS,
    TargetPlatform.android,
  });

  testWidgets('the grip moves a line with its quotes, taps still edit', (
    tester,
  ) async {
    final store = await _open(tester);
    final original = store.selectedOption!;
    final other = store.options.last;
    final grip = _grip('Dinner');
    await tester.tap(grip);
    await tester.pumpAndSettle();
    expect(find.text('Edit cost item'), findsNothing);
    final drag = await _drag(tester, grip, tester.getCenter(_grip('Fee 2')));
    await drag.up();
    await tester.pumpAndSettle();
    expect(_order(store), ['1', '2', '0']);
    expect(store.selectedOptionId, original.id);
    expect(store.selectedOption!.items.last, same(original.items.first));
    expect(store.selectedOption!.total, original.total);
    expect(store.options.last, same(other));
    expect(find.text('Edit cost item'), findsNothing);

    await tester.tap(find.text('Buffet'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Plated'));
    await tester.pumpAndSettle();
    expect(store.selectedOption!.items.last.selectedChoiceId, 'b');
    await tester.tap(find.text('Dinner'));
    await tester.pumpAndSettle();
    expect(find.text('Edit cost item'), findsOneWidget);
  }, variant: platforms);

  testWidgets('row menus offer only valid moves', (tester) async {
    final store = await _open(tester);
    await tester.tap(find.byTooltip('Manage Dinner'));
    await tester.pumpAndSettle();
    expect(find.text('Move up'), findsNothing);
    await tester.tap(find.text('Move down'));
    await tester.pumpAndSettle();
    expect(_order(store), ['1', '0', '2']);
    await tester.tap(find.byTooltip('Manage Dinner'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Move up'));
    await tester.pumpAndSettle();
    expect(_order(store), ['0', '1', '2']);
    final option = store.selectedOption!;
    store.saveOption(option.copyWith(items: [option.items.first]));
    await tester.pumpAndSettle();
    expect(_grip('Dinner'), findsNothing);
    await tester.tap(find.byTooltip('Manage Dinner'));
    await tester.pumpAndSettle();
    expect(find.text('Move up'), findsNothing);
    expect(find.text('Move down'), findsNothing);
  }, variant: platforms);

  Future<void> itemMenu(WidgetTester tester, String action) async {
    await tester.tap(find.byTooltip('Manage Dinner'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(action));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'duplicate keeps the original quote independent in a single venue',
    (tester) async {
      final store = await _open(tester, count: 1);
      store.deleteOption('willow');
      store.deleteOption('seaside');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Manage Dinner'));
      await tester.pumpAndSettle();
      expect(find.text('Copy to another option'), findsNothing);
      await tester.tap(find.text('Duplicate item'));
      await tester.pumpAndSettle();
      expect(find.text('Dinner'), findsNWidgets(2));
      expect(find.text('Duplicated “Dinner”.'), findsOneWidget);
      final picker = find.byTooltip('Choose quote for Dinner').last;
      await tester.ensureVisible(picker);
      await tester.pumpAndSettle();
      await tester.tap(picker);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Plated'));
      await tester.pumpAndSettle();
      final items = store.selectedOption!.items;
      expect(items.first.selectedChoice!.name, 'Buffet');
      expect(items.last.selectedChoice!.name, 'Plated');
    },
    variant: platforms,
  );

  testWidgets('copy previews the target cost and only View switches venues', (
    tester,
  ) async {
    final store = await _open(tester);
    final source = store.selectedOption!;
    final target = store.options.last;
    await itemMenu(tester, 'Copy to another option');
    expect(find.byKey(const ValueKey(('copy-to', 'glass'))), findsNothing);
    expect(find.text(r'80 guests · +$4,000'), findsOneWidget);
    // Simulate shared changes to both venues while choosing a destination.
    store.saveOption(target.copyWith(guests: 25));
    store.saveOption(
      source.copyWith(
        items: [source.items.first.selectChoice('b'), ...source.items.skip(1)],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(r'25 guests · +$2,000'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey(('copy-to', 'seaside'))));
    await tester.pumpAndSettle();
    expect(store.selectedOptionId, 'glass');
    expect(_order(store), ['0', '1', '2']);
    expect(store.options.last.items.last.name, 'Dinner');
    expect(store.options.last.items.last.selectedChoice!.name, 'Plated');
    expect(find.text('Copied “Dinner” to Seaside Pavilion.'), findsOneWidget);
    await tester.tap(find.text('View'));
    await tester.pumpAndSettle();
    expect(store.selectedOptionId, target.id);
  }, variant: platforms);

  testWidgets('cancelling or losing the source cannot add an item', (
    tester,
  ) async {
    final store = await _open(tester);
    final before = store.exportJson();
    await itemMenu(tester, 'Copy to another option');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(store.exportJson(), before);

    await itemMenu(tester, 'Copy to another option');
    store.deleteOption('willow');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey(('copy-to', 'willow'))), findsNothing);
    store.saveOption(store.selectedOption!.copyWith(items: []));
    await tester.pumpAndSettle();
    expect(find.text('This item is no longer available.'), findsOneWidget);
    expect(find.byKey(const ValueKey(('copy-to', 'seaside'))), findsNothing);
    final changed = store.exportJson();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(store.exportJson(), changed);
  }, variant: platforms);

  testWidgets('Alt and arrow keys keep focus on the item being moved', (
    tester,
  ) async {
    final store = await _open(tester);
    Focus.of(tester.element(find.text('Dinner'))).requestFocus();
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    for (var i = 0; i < 2; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
    }
    expect(_order(store), ['1', '2', '0']);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    expect(_order(store), ['1', '0', '2']);
  });

  for (final moving in [false, true]) {
    final stage = moving ? 'while dragging' : 'on pointer down';
    testWidgets('a live reorder $stage cannot move another item', (
      tester,
    ) async {
      final store = await _open(tester);
      final from = _grip('Dinner');
      final start = tester.getCenter(from);
      final end = tester.getCenter(_grip('Fee 2'));
      final drag = moving
          ? await _drag(tester, from, end)
          : await tester.startGesture(start);
      final option = store.selectedOption!;
      store.saveOption(option.copyWith(items: option.items.reversed.toList()));
      await tester.pump();
      await drag.moveTo(start + const Offset(0, 24));
      await tester.pump();
      await drag.moveTo(end);
      await tester.pump();
      await drag.up();
      await tester.pumpAndSettle();
      expect(_order(store), ['2', '1', '0']);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('dragging at the viewport edge scrolls long cost lists', (
    tester,
  ) async {
    final store = await _open(tester, count: 50);
    final grip = _grip('Dinner');
    final scroll = Scrollable.of(tester.element(grip)).position;
    final initial = scroll.pixels;
    final x = tester.getCenter(grip).dx;
    final drag = await _drag(tester, grip, Offset(x, 843));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(scroll.pixels, greaterThan(initial + 100));
    await drag.moveTo(Offset(x, 710));
    await tester.pump();
    await drag.up();
    await tester.pumpAndSettle();
    expect(_order(store).toList().indexOf('0'), greaterThan(5));
  });
}
