import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoActionSheet;
import 'package:everafter/features/budget_page.dart';
import 'package:everafter/mobile.dart';
import 'package:everafter/planner.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _open(WidgetTester tester, PlannerStore store, Size size) async {
  tester.view.reset();
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(body: BudgetPage(store: store)),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  const phones = TargetPlatformVariant({
    TargetPlatform.android,
    TargetPlatform.iOS,
  });

  testWidgets(
    'phones can browse without changing the plan, then select or duplicate an option',
    (tester) async {
      final store = PlannerStore.sample();
      await _open(tester, store, const Size(390, 844));
      expect(find.text('Cost breakdown').hitTestable(), findsOneWidget);
      expect(find.text('Add item').hitTestable(), findsOneWidget);
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        closeTo(store.selectedOption!.total / store.budget, .001),
      );

      final first = find.byKey(const ValueKey('glass'));
      final second = find.byKey(const ValueKey('willow'));
      final left = tester.getTopLeft(first).dx;
      await tester.drag(first, const Offset(-220, 0));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(second).dx, closeTo(left, 1));
      expect(store.selectedOptionId, 'glass');
      await tester.tap(find.text('Willow Estate'));
      await tester.pumpAndSettle();
      expect(store.selectedOptionId, 'willow');
      expect(find.text('Over budget'), findsOneWidget);

      await tester.tap(find.byTooltip('Manage Willow Estate'));
      await tester.pumpAndSettle();
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        expect(find.byType(CupertinoActionSheet), findsOneWidget);
      } else {
        expect(find.byType(PopupMenuItem<String>), findsWidgets);
      }
      await tester.tap(find.text('Duplicate option'));
      await tester.pumpAndSettle();
      expect(store.selectedOption!.name, 'Willow Estate (copy)');
      expect(find.text('Willow Estate (copy)').hitTestable(), findsOneWidget);

      await tester.tap(find.byTooltip('Select an event option'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(CheckedPopupMenuItem<String>, 'The Glasshouse'),
      );
      await tester.pumpAndSettle();
      expect(store.selectedOptionId, 'glass');
      expect(tester.getTopLeft(first).dx, closeTo(left, 1));
      expect(tester.takeException(), isNull);
    },
    variant: phones,
  );

  testWidgets(
    'phone target and per-guest pricing work with large text and a keyboard',
    (tester) async {
      final store = PlannerStore.sample();
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _open(tester, store, const Size(320, 640));
      Future<void> tap(Finder control) async {
        await tester.ensureVisible(control);
        await tester.pumpAndSettle();
        await tester.tap(control);
        await tester.pumpAndSettle();
      }

      await tap(find.byTooltip('Edit budget target'));
      tester.view.viewInsets = const FakeViewPadding(bottom: 255);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText), '0');
      expect(find.text('Save budget').hitTestable(), findsOneWidget);
      await tap(find.text('Save budget'));
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(store.budget, 0);
      expect(find.text('Over budget'), findsOneWidget);
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        1,
      );

      final option = store.selectedOption!;
      await tap(find.text('Add item'));
      final fields = find.descendant(
        of: find.byType(PlannerEditor),
        matching: find.byType(EditableText),
      );
      await tester.enterText(fields.first, 'Cake');
      await tap(find.text('Per guest'));
      tester.view.viewInsets = const FakeViewPadding(bottom: 255);
      await tester.pumpAndSettle();
      await tester.enterText(fields.last, '4.50');
      expect(find.text('Add cost item').hitTestable(), findsOneWidget);
      await tap(find.text('Add cost item'));
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(store.selectedOption!.total, option.total + 4.5 * option.guests);
      expect(tester.takeException(), isNull);
    },
    variant: phones,
  );

  testWidgets('Budget currency button opens and switches the mobile plan', (
    tester,
  ) async {
    final store = PlannerStore.sample();
    await _open(tester, store, const Size(360, 760));
    final original = store.selectedOption!.total;
    await tester.tap(find.byTooltip('Change currency'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('currency-search')),
      'EGP',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('EGP').last);
    await tester.pumpAndSettle();
    expect(find.text('Currency · EGP'), findsOneWidget);
    expect(find.text(store.money(original)), findsWidgets);
    expect(store.selectedOption!.total, original);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'budget target and quote edits use the selected currency and preserve untouched amounts',
    (tester) async {
      final store = PlannerStore.sample();
      store.setBudget(123.45, 'USD');
      store.selectDisplayCurrency('EUR', rate: 0.01);
      final current = store.selectedOption!;
      final first = current.items.first.copyWith(amount: 123.45);
      store.saveOption(
        current.copyWith(items: [first, ...current.items.skip(1)]),
      );
      await _open(tester, store, const Size(1180, 980));
      Future<void> editBudget() async {
        final target = find.text('of ${store.money(store.budget)}');
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      final fields = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(EditableText),
      );
      await editBudget();
      expect(tester.widget<EditableText>(fields.first).controller.text, '1.23');
      await tester.tap(find.text('Save budget'));
      await tester.pumpAndSettle();
      expect(store.budget, 123.45);
      await editBudget();
      await tester.enterText(fields.first, '2.00');
      await tester.tap(find.text('Save budget'));
      await tester.pumpAndSettle();
      expect(store.budget, 200);
      expect(store.currencyCode, 'USD');
      expect(store.displayCurrencyCode, 'EUR');
      await tester.ensureVisible(find.text(first.name));
      await tester.tap(find.text(first.name));
      await tester.pumpAndSettle();
      expect(tester.widget<EditableText>(fields.last).controller.text, '1.23');
      await tester.enterText(fields.first, 'Renamed venue fee');
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();
      expect(store.selectedOption!.items.first.amount, 123.45);
      await tester.ensureVisible(find.text('Renamed venue fee'));
      await tester.tap(find.text('Renamed venue fee'));
      await tester.pumpAndSettle();
      await tester.enterText(fields.last, '4.25');
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();
      expect(store.selectedOption!.items.first.amount, 425);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'create a scenario, add per-person dinner and revise the guest count',
    (tester) async {
      final store = PlannerStore();
      await _open(tester, store, const Size(1180, 980));
      await tester.tap(find.text('Add option').first);
      await tester.pumpAndSettle();
      final optionDialog = find.byType(AlertDialog);
      final fields = find.descendant(
        of: optionDialog,
        matching: find.byType(EditableText),
      );
      await tester.enterText(fields.at(0), 'Courtyard wedding');
      await tester.enterText(fields.at(2), '75');
      await tester.tap(find.text('Create option'));
      await tester.pumpAndSettle();
      expect(store.selectedOption?.guests, 75);

      await tester.tap(find.text('Add item'));
      await tester.pumpAndSettle();
      final itemFields = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(EditableText),
      );
      await tester.enterText(itemFields.first, 'Dinner');
      await tester.tap(find.text('Per guest'));
      await tester.enterText(itemFields.last, '82.50');
      await tester.tap(find.text('Add cost item'));
      await tester.pumpAndSettle();
      expect(store.selectedOption?.total, 6187.5);

      await tester.tap(find.byTooltip('Manage Courtyard wedding'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit option'));
      await tester.pumpAndSettle();
      await tester.enterText(fields.at(2), '80');
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();
      expect(store.selectedOption?.total, 6600);

      await tester.tap(find.byTooltip('Manage Courtyard wedding'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Duplicate option'));
      await tester.pumpAndSettle();
      expect(store.options.length, 2);
      expect(store.selectedOption?.name, 'Courtyard wedding (copy)');
      expect(store.selectedOption?.total, 6600);
      expect(
        store.options.first.items.first.id,
        isNot(store.options.last.items.first.id),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'mobile comparison selects another option and shows its line items',
    (tester) async {
      final store = PlannerStore.sample();
      await _open(tester, store, const Size(390, 820));
      final name = find.text('Seaside Pavilion');
      await tester.ensureVisible(name);
      await tester.tap(name);
      await tester.pumpAndSettle();
      expect(store.selectedOption?.id, 'seaside');
      expect(find.text('Coastal family-style menu'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'replacing an example price updates the total and clears its sample label',
    (tester) async {
      final store = PlannerStore.sample();
      final original = store.selectedOption!;
      final first = original.items.first;
      expect(first.isExample, isTrue);
      await _open(tester, store, const Size(1180, 980));
      await tester.ensureVisible(find.text(first.name));
      await tester.tap(find.text(first.name));
      await tester.pumpAndSettle();
      final fields = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(EditableText),
      );
      await tester.enterText(fields.last, '-1');
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.enterText(fields.last, '8,100.50');
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();
      expect(store.selectedOption!.items.first.isExample, isFalse);
      expect(
        store.selectedOption!.total,
        original.total - first.amount + 8100.50,
      );
      await tester.tap(find.byTooltip('Manage ${first.name}'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete item'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(store.selectedOption!.items.length, original.items.length - 1);
      expect(tester.takeException(), isNull);
    },
  );
}
