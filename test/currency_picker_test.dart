import 'dart:convert';

import 'package:everafter/currencies.dart';
import 'package:everafter/design.dart';
import 'package:everafter/features/currency_picker.dart';
import 'package:everafter/planner.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Finder _key(String key) => find.byKey(ValueKey(key));

Future<void> _mount(WidgetTester tester, PlannerStore store, Size size) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: plannerTheme(),
      home: Scaffold(
        body: Builder(
          builder: (context) => FilledButton(
            onPressed: () => showCurrencyPicker(context, store),
            child: const Text('Open picker'),
          ),
        ),
      ),
    ),
  );
  await _open(tester);
}

Future<void> _open(WidgetTester tester) async {
  await tester.tap(find.text('Open picker'));
  await tester.pumpAndSettle();
}

Future<void> _search(WidgetTester tester, String term) async {
  await tester.enterText(_key('currency-search'), term);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'the phone currency search stays focused when the keyboard opens',
    (tester) async {
      final store = PlannerStore();
      await _mount(tester, store, const Size(320, 620));
      await tester.tap(_key('currency-search'));
      await tester.pumpAndSettle();
      tester.view.viewInsets = const FakeViewPadding(bottom: 290);
      await tester.pumpAndSettle();
      final field = tester.widget<EditableText>(find.byType(EditableText));
      expect(field.focusNode.hasFocus, isTrue);
      tester.testTextInput.enterText('EGP');
      await tester.pumpAndSettle();
      final row = _key('currency-select-EGP');
      await tester.ensureVisible(row);
      await tester.pumpAndSettle();
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(store.displayCurrencyCode, 'EGP');
      expect(tester.takeException(), isNull);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.iOS,
      TargetPlatform.android,
    }),
  );

  testWidgets('assistive technology can activate the currency independently', (
    tester,
  ) async {
    final store = PlannerStore()
      ..selectDisplayCurrency('EGP', rate: 1000000.01)
      ..selectDisplayCurrency('USD');
    await _mount(tester, store, const Size(390, 800));
    await _search(tester, 'EGP');
    expect(find.text('1 USD ≈ 1000000 EGP · Custom'), findsOneWidget);
    tester.semantics.tap(
      find.semantics.byLabel(RegExp(r'^EGP, Egyptian Pound')),
    );
    await tester.pumpAndSettle();
    expect(store.displayCurrencyCode, 'EGP');
    expect(store.favoriteCurrencies, isEmpty);
    expect(find.text('Display currency'), findsNothing);
  });

  testWidgets(
    'desktop favorites pin, remain independent of selection, and work with search',
    (tester) async {
      final store = PlannerStore.sample();
      final originalTotal = store.selectedOption!.total;
      await _mount(tester, store, const Size(1200, 900));
      expect(find.textContaining(currencyRateDate), findsOneWidget);
      expect(find.textContaining(currencyRateSource), findsOneWidget);
      await _search(tester, 'egyptian');
      expect(find.text(currencyNames['EGP']!), findsOneWidget);
      expect(_key('currency-row-USD'), findsNothing);
      await tester.tap(find.byTooltip('Add EGP to favorites'));
      await tester.pumpAndSettle();
      expect(store.favoriteCurrencies, contains('EGP'));
      expect(store.displayCurrencyCode, 'USD');
      expect(find.text('Display currency'), findsOneWidget);
      await tester.tap(find.byTooltip('Clear search'));
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(_key('currency-row-EGP')).dy,
        lessThan(tester.getTopLeft(find.text('ALL CURRENCIES')).dy),
      );
      await _search(tester, ' eGp ');
      await tester.tap(_key('currency-select-EGP'));
      await tester.pumpAndSettle();
      expect(store.displayCurrencyCode, 'EGP');
      expect(store.currencyCode, 'USD');
      expect(store.selectedOption!.total, originalTotal);
      expect(find.text('Display currency'), findsNothing);
      await _open(tester);
      await tester.tap(find.byTooltip('Remove EGP from favorites'));
      await tester.pumpAndSettle();
      expect(store.favoriteCurrencies, isNot(contains('EGP')));
      expect(store.displayCurrencyCode, 'EGP');
      await _search(tester, 'no such currency');
      expect(find.text('No matching currencies'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Clear search'));
      await tester.pumpAndSettle();
      expect(_key('currency-row-EGP'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'compact phone validates custom rates and can restore the dated reference',
    (tester) async {
      final store = PlannerStore();
      final reference = store.rateFor('EGP');
      await _mount(tester, store, const Size(340, 630));
      await _search(tester, 'EGP');
      await tester.tap(find.byTooltip('Edit exchange rate for EGP'));
      await tester.pumpAndSettle();
      expect(find.text('EGP per USD'), findsOneWidget);
      final input = _key('currency-rate-input');
      await tester.enterText(input, '0');
      await tester.tap(find.text('Use EGP'));
      await tester.pumpAndSettle();
      expect(find.text('Enter a positive exchange rate.'), findsOneWidget);
      expect(store.displayCurrencyCode, 'USD');
      await tester.enterText(input, '54.25');
      await tester.tap(find.text('Use EGP'));
      await tester.pumpAndSettle();
      expect(store.displayRate, 54.25);
      expect(store.displayCurrencyCode, 'EGP');
      expect(store.hasCustomRate('EGP'), isTrue);
      expect(find.text('Display currency'), findsNothing);
      await _open(tester);
      expect(find.text('1 USD ≈ 54.25 EGP · Custom'), findsOneWidget);
      await tester.tap(_key('currency-rate-EGP'));
      await tester.pumpAndSettle();
      expect(find.text('Save rate'), findsOneWidget);
      await tester.tap(find.text('Use reference rate'));
      await tester.pumpAndSettle();
      expect(store.rateFor('EGP'), reference);
      expect(store.hasCustomRate('EGP'), isFalse);
      expect(store.displayCurrencyCode, 'EGP');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'missing reference rates require an explicit rate and support cancellation',
    (tester) async {
      final json = jsonDecode(PlannerStore.sample().exportJson()) as Json;
      json['currencyCode'] = 'ZZZ';
      json.remove('displayCurrencyCode');
      final store = PlannerStore()..restore(jsonEncode(json), persist: false);
      await _mount(tester, store, const Size(390, 700));
      await _search(tester, 'USD');
      expect(find.text('Enter an exchange rate'), findsOneWidget);
      await tester.tap(_key('currency-select-USD'));
      await tester.pumpAndSettle();
      expect(find.text('USD per ZZZ'), findsOneWidget);
      expect(
        tester.widget<TextField>(_key('currency-rate-input')).controller!.text,
        isEmpty,
      );
      await tester.tap(find.byTooltip('Cancel'));
      await tester.pumpAndSettle();
      expect(store.displayCurrencyCode, 'ZZZ');
      expect(store.rateFor('USD'), isNull);
      await tester.tap(_key('currency-select-USD'));
      await tester.pumpAndSettle();
      await tester.enterText(_key('currency-rate-input'), '0.50');
      await tester.tap(find.text('Use USD'));
      await tester.pumpAndSettle();
      expect(store.displayCurrencyCode, 'USD');
      expect(store.rateFor('USD'), 0.5);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a short landscape viewport still scrolls to the search result and its star',
    (tester) async {
      final store = PlannerStore();
      await _mount(tester, store, const Size(630, 320));
      await _search(tester, 'EGP');
      final star = _key('currency-favorite-EGP');
      await tester.scrollUntilVisible(
        star,
        100,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.tap(star);
      await tester.pumpAndSettle();
      expect(store.favoriteCurrencies, contains('EGP'));
      expect(store.displayCurrencyCode, 'USD');
      final choose = _key('currency-select-EGP');
      await tester.ensureVisible(choose);
      await tester.tap(choose);
      await tester.pumpAndSettle();
      expect(store.displayCurrencyCode, 'EGP');
      expect(tester.takeException(), isNull);
    },
  );
}
