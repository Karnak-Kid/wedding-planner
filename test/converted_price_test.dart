import 'package:everafter/features/budget_page.dart';
import 'package:everafter/mobile.dart';
import 'package:everafter/planner.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

PlannerStore _plan({List<CostItem> items = const []}) => PlannerStore()
  ..saveOption(
    BudgetOption(
      id: 'hall',
      name: 'Town hall',
      description: '',
      guests: 100,
      items: items,
    ),
  )
  ..selectDisplayCurrency('EGP');

Future<void> _open(WidgetTester tester, PlannerStore store) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(body: BudgetPage(store: store)),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder control) async {
  await tester.ensureVisible(control);
  await tester.pumpAndSettle();
  await tester.tap(control);
  await tester.pumpAndSettle();
}

Finder get _fields => find.descendant(
  of: find.byType(PlannerEditor).last,
  matching: find.byType(EditableText),
);

double _price(WidgetTester tester) => double.parse(
  tester.widget<EditableText>(_fields.last).controller.text.replaceAll(',', ''),
);

void main() {
  const phones = TargetPlatformVariant({
    TargetPlatform.android,
    TargetPlatform.iOS,
  });

  testWidgets('10,000 EGP stays exact after saving and reopening a USD plan', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = _plan();
    expect(store.currencyCode, 'USD');
    expect(store.hasCustomRate('EGP'), isFalse);
    await _open(tester, store);
    await _tap(tester, find.text('Add item'));
    await tester.enterText(_fields.first, 'Venue rental');
    await tester.enterText(_fields.last, '10000');
    await _tap(tester, find.text('Add cost item'));

    final item = store.selectedOption!.items.single;
    expect(store.toDisplay(item.amount), closeTo(10000, .000001));
    final row = find.byKey(ValueKey(item.id));
    expect(
      find.descendant(
        of: row,
        matching: find.textContaining(RegExp(r'10,000(?:\.00)?$')),
      ),
      findsOneWidget,
    );

    final reopened = PlannerStore()..restore(store.exportJson());
    await _open(tester, reopened);
    expect(reopened.displayCurrencyCode, 'EGP');
    expect(
      reopened.toDisplay(reopened.selectedOption!.total),
      closeTo(10000, .000001),
    );
    await _tap(tester, find.text('Venue rental'));
    expect(_price(tester), 10000);
  });

  testWidgets('an edited EGP quote keeps its unit price and full guest total', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = _plan(
      items: const [
        CostItem(
          id: 'meal',
          name: 'Dinner',
          category: 'Catering',
          amount: 20,
          perGuest: false,
        ),
      ],
    );
    await _open(tester, store);
    await _tap(tester, find.text('Compare quotes'));
    await _tap(tester, find.byTooltip('Manage Original quote'));
    await _tap(tester, find.text('Edit quote'));
    await _tap(tester, find.text('Per guest'));
    await tester.enterText(_fields.last, '100.01');
    await _tap(tester, find.text('Apply changes'));
    expect(find.textContaining('100.01 × 100 guests'), findsOneWidget);
    expect(
      find.textContaining(RegExp(r'10,001(?:\.00)? total$')),
      findsOneWidget,
    );
    await _tap(tester, find.text('Save options'));

    final reopened = PlannerStore()..restore(store.exportJson());
    final option = reopened.selectedOption!;
    final quote = option.items.single.selectedChoice!;
    expect(quote.perGuest, isTrue);
    expect(reopened.toDisplay(quote.amount), closeTo(100.01, .000001));
    expect(reopened.toDisplay(option.total), closeTo(10001, .000001));
    await _open(tester, reopened);
    await _tap(tester, find.text('Dinner'));
    expect(_price(tester), 100.01);
  }, variant: phones);
}
