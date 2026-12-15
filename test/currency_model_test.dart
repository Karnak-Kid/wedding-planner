import 'dart:convert';

import 'package:everafter/currencies.dart';
import 'package:everafter/planner.dart';
import 'package:flutter_test/flutter_test.dart';

Json legacyPlan(String code) =>
    (jsonDecode(PlannerStore.sample().exportJson()) as Json)
      ..['currencyCode'] = code
      ..remove('displayCurrencyCode')
      ..remove('favoriteCurrencies')
      ..remove('customCurrencyRates');

void main() {
  test('existing plans retain their base, quotes, and display currency', () {
    final legacy = legacyPlan('EGP');
    final store = PlannerStore()..restore(jsonEncode(legacy));
    expect(store.currencyCode, 'EGP');
    expect(store.displayCurrencyCode, 'EGP');
    expect(store.displayRate, 1);
    expect(store.favoriteCurrencies, isEmpty);
    expect(store.toDisplay(store.budget), legacy['budget']);
    final rate = currencyUsdRates['EUR']! / currencyUsdRates['EGP']!;
    store.selectDisplayCurrency('EUR');
    expect(store.displayRate, closeTo(rate, 1e-12));
    expect(store.toDisplay(100), closeTo(100 * rate, 1e-10));
    expect(store.toBase(store.toDisplay(78.91)), closeTo(78.91, 1e-10));
    for (var i = 0; i < 20; i++) {
      store.selectDisplayCurrency('USD');
      store.selectDisplayCurrency('EGP');
    }
    final restored = jsonDecode(store.exportJson()) as Json;
    for (final key in legacy.keys) {
      expect(restored[key], legacy[key], reason: key);
    }
  });

  test(
    'favorites and a custom rate are saved without touching other data',
    () async {
      final writes = <String>[];
      final store = PlannerStore.sample(writer: (s) async => writes.add(s));
      final before = jsonDecode(store.exportJson()) as Json;
      store.toggleFavoriteCurrency('EUR');
      store.toggleFavoriteCurrency('EGP');
      expect(store.displayCurrencyCode, 'USD');
      store.selectDisplayCurrency('EUR', rate: 0.875);
      expect(store.hasCustomRate('EUR'), isTrue);
      expect(store.money(1200), '€1,050');
      expect(store.money(10), '€8.75');
      store.toggleFavoriteCurrency('EUR');
      expect(store.displayCurrencyCode, 'EUR');
      await store.saved;
      final backup = jsonDecode(writes.last) as Json;
      for (final key in [
        'budget',
        'currencyCode',
        'options',
        'events',
        'tasks',
        'notes',
      ]) {
        expect(backup[key], before[key], reason: key);
      }
      final reopened = PlannerStore()..restore(writes.last, persist: false);
      expect(reopened.favoriteCurrencies, ['EGP']);
      expect(
        () => reopened.favoriteCurrencies.add('EUR'),
        throwsUnsupportedError,
      );
      expect(reopened.displayCurrencyCode, 'EUR');
      expect(reopened.displayRate, 0.875);
      reopened.selectDisplayCurrency('USD');
      reopened.selectDisplayCurrency('EUR');
      expect(reopened.displayRate, 0.875);
      reopened.resetRate('EUR');
      expect(reopened.hasCustomRate('EUR'), isFalse);
      expect(reopened.displayCurrencyCode, 'EUR');
      expect(
        reopened.displayRate,
        currencyUsdRates['EUR']! / currencyUsdRates['USD']!,
      );
    },
  );

  test('conversion preserves sub-cent unit prices and whole totals', () {
    final store = PlannerStore.sample();
    for (final (code, rate, price) in [
      ('EGP', 54.24098753, 10000.0),
      ('EGP', 54.25, .01),
      ('JPY', 154.61, 1.0),
      ('KWD', .307, 5.123),
      ('VND', 26000.0, 1.0),
    ]) {
      store.selectDisplayCurrency(code, rate: rate);
      final option = store.options.first;
      final converted = store.toBase(price);
      final item = option.items.first.copyWith(
        amount: converted,
        perGuest: true,
      );
      final total = option.copyWith(items: [item], guests: 100).total;
      expect(store.toDisplay(total), closeTo(100 * price, 1e-8), reason: code);
      store.setBudget(store.toBase(100 * price), store.currencyCode);
      expect(store.remainingBudget(total), 0, reason: code);
      expect(store.money(total), store.money(store.budget), reason: code);
    }
  });

  test('invalid selections cannot change the saved plan', () {
    final store = PlannerStore()..selectDisplayCurrency('EUR', rate: 0.9);
    final before = store.exportJson();
    for (final rate in [-1.0, 0.0, 1e-10, 1e10, double.infinity, double.nan]) {
      expect(
        () => store.selectDisplayCurrency('USD', rate: rate),
        throwsArgumentError,
      );
      expect(
        () => store.selectDisplayCurrency('EUR', rate: rate),
        throwsArgumentError,
      );
    }
    expect(
      () => store.selectDisplayCurrency('USD', rate: 2),
      throwsArgumentError,
    );
    expect(
      () => store.selectDisplayCurrency('bogus', rate: 2),
      throwsArgumentError,
    );
    expect(() => store.toggleFavoriteCurrency('bogus'), throwsArgumentError);
    expect(store.rateFor('bogus'), isNull);
    expect(store.exportJson(), before);
  });

  test(
    'legacy base currencies outside the catalog allow manual conversion',
    () {
      final store = PlannerStore()..restore(jsonEncode(legacyPlan('ZZZ')));
      expect(store.displayCurrencyCode, 'ZZZ');
      expect(store.rateFor('ZZZ'), 1);
      expect(store.rateFor('USD'), isNull);
      expect(() => store.selectDisplayCurrency('USD'), throwsStateError);
      store.toggleFavoriteCurrency('ZZZ');
      store.selectDisplayCurrency('USD', rate: 0.25);
      expect(store.money(100), r'$25');
      final copy = PlannerStore()..restore(store.exportJson());
      expect(copy.currencyCode, 'ZZZ');
      expect(copy.favoriteCurrencies, ['ZZZ']);
      expect(copy.toBase(25), 100);
      copy.resetRate('USD');
      expect(copy.displayCurrencyCode, 'ZZZ');
      expect(copy.rateFor('USD'), isNull);
    },
  );

  test('bad currency preferences in a backup do not replace an open plan', () {
    final store = PlannerStore.sample()..toggleFavoriteCurrency('USD');
    final original = store.exportJson();
    for (final patch in <Json>[
      {'displayCurrencyCode': 'bogus'},
      {
        'favoriteCurrencies': ['EUR', 1],
      },
      {
        'customCurrencyRates': {'USD': 1},
      },
      {
        'customCurrencyRates': {'EUR': 0},
      },
      {
        'customCurrencyRates': {'EUR': 1e26},
      },
      {
        'customCurrencyRates': {'bogus': 2},
      },
      {'customCurrencyRates': []},
      {'currencyCode': 'ZZZ', 'displayCurrencyCode': 'EUR'},
    ]) {
      final data = (jsonDecode(original) as Json)..addAll(patch);
      expect(() => store.restore(jsonEncode(data)), throwsFormatException);
      expect(store.exportJson(), original);
    }
  });

  test(
    'editing a budget keeps its view and rates when its base stays the same',
    () {
      final store = PlannerStore()
        ..toggleFavoriteCurrency('EUR')
        ..selectDisplayCurrency('EUR', rate: 0.8);
      store.setBudget(store.toBase(800), store.currencyCode);
      expect(store.displayCurrencyCode, 'EUR');
      expect(store.displayRate, 0.8);
      expect(store.budget, 1000);
      store.setBudget(2000, 'GBP');
      expect(store.currencyCode, 'GBP');
      expect(store.displayCurrencyCode, 'GBP');
      expect(store.rateFor('GBP'), 1);
      expect(store.hasCustomRate('EUR'), isFalse);
      expect(store.favoriteCurrencies, ['EUR']);
    },
  );
}
