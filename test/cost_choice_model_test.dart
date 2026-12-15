import 'dart:convert';

import 'package:everafter/planner.dart';
import 'package:flutter_test/flutter_test.dart';

const _line = CostItem(
  id: 'line',
  name: 'Dinner',
  category: 'Food',
  amount: 75,
  perGuest: true,
  isExample: true,
);
const _menu = CostChoice(
  id: 'menu',
  name: 'Menu A',
  amount: 75,
  perGuest: true,
  isExample: true,
);
const _package = CostChoice(
  id: 'package',
  name: 'Buffet package',
  amount: 500.25,
  perGuest: false,
);
const _other = CostItem(
  id: 'delivery',
  name: 'Delivery',
  category: 'Food',
  amount: 20.50,
  perGuest: false,
);
BudgetOption _venue(CostItem item, {int guests = 10}) => BudgetOption(
  id: 'venue',
  name: 'Venue',
  description: '',
  guests: guests,
  items: [item, _other],
);

void main() {
  test('a classic line item keeps its original JSON and price', () {
    final legacy = <String, dynamic>{
      'id': 'line',
      'name': 'Dinner',
      'category': 'Food',
      'amount': 75.0,
      'perGuest': true,
      'isExample': true,
    };
    final restored = CostItem.fromJson(legacy);
    expect(restored.toJson(), legacy);
    expect(restored.choices, isEmpty);
    expect(restored.selectedChoiceId, isNull);
    expect(_venue(restored).total, 770.50);
    final copy = restored.duplicate();
    expect(copy.id, isNot(restored.id));
    expect(copy.choices, isEmpty);
    expect(copy.totalFor(10), 750);
  });

  test('selection uses exactly one quote at any guest count', () {
    final original = _line.withChoices([_menu, _package], _menu.id);
    final switched = original.selectChoice(_package.id);
    expect(_venue(original).total, 770.50);
    expect(_venue(original, guests: 0).total, 20.50);
    expect(_venue(switched, guests: 0).total, 520.75);
    expect(_venue(switched, guests: 200).total, 520.75);
    expect(switched.amount, 500.25);
    expect(switched.perGuest, isFalse);
    expect(switched.isExample, isFalse);
    expect(switched.selectChoice(_menu.id).isExample, isTrue);
    expect(original.selectedChoiceId, _menu.id);
    expect(switched.selectChoice(_package.id), same(switched));
    expect(() => switched.selectChoice('missing'), throwsArgumentError);
    final fractional = _menu.copyWith(amount: 7.234);
    final perGuest = _line.withChoices([fractional], fractional.id);
    expect(perGuest.totalFor(3), closeTo(21.702, 1e-12));
    expect(fractional.totalFor(3), perGuest.totalFor(3));
    final complimentary = _menu.copyWith(amount: 0);
    expect(
      _line.withChoices([complimentary], complimentary.id).totalFor(10),
      0,
    );
  });

  test(
    'edits and copies preserve unselected quotes and remap duplicate IDs',
    () {
      final list = [_menu, _package];
      final original = _line.withChoices(list, _menu.id);
      list.clear();
      expect(() => original.choices.clear(), throwsUnsupportedError);
      final edited = original.copyWith(
        name: 'Reception dinner',
        category: 'Catering',
        amount: 40.50,
        perGuest: false,
        isExample: false,
      );
      expect(edited.selectedChoice!.amount, 40.50);
      expect(edited.selectedChoice!.perGuest, isFalse);
      expect(edited.selectedChoice!.isExample, isFalse);
      expect(edited.selectedChoice!.name, _menu.name);
      expect(edited.choices.last.toJson(), _package.toJson());
      expect(original.amount, 75);
      final duplicate = edited.duplicate();
      expect(duplicate.id, isNot(edited.id));
      expect(duplicate.selectedChoiceId, duplicate.choices.first.id);
      expect(
        duplicate.choices.map((c) => c.id).toSet().intersection({
          _menu.id,
          _package.id,
        }),
        isEmpty,
      );
      expect(
        duplicate.choices.map((c) => c.name),
        edited.choices.map((c) => c.name),
      );
      expect(duplicate.totalFor(10), 40.50);
      expect(
        duplicate.selectChoice(duplicate.choices.last.id).totalFor(10),
        500.25,
      );
      expect(edited.selectedChoiceId, _menu.id);
      expect(edited.name, 'Reception dinner');
    },
  );

  test(
    'the saved plan and backup remember the original-currency selection',
    () async {
      String? written;
      final store = PlannerStore(
        writer: (snapshot) async {
          written = snapshot;
        },
      );
      final item = _line.withChoices([_menu, _package], _package.id);
      store.saveOption(_venue(item));
      store.selectDisplayCurrency('EUR', rate: 0.5);
      await store.saved;
      final restored = PlannerStore()..restore(written!);
      final venue = restored.selectedOption!;
      final savedItem = venue.items.first;
      expect(restored.exportJson(), written);
      expect(restored.toDisplay(venue.total), 260.375);
      expect(savedItem.choices.length, 2);
      expect(savedItem.selectedChoiceId, _package.id);
      expect(savedItem.toJson()['amount'], _package.amount);
      expect(savedItem.toJson()['perGuest'], _package.perGuest);
      expect(savedItem.selectChoice(_menu.id).totalFor(10), 750);
    },
  );

  test('malformed selections and prices cannot replace the current plan', () {
    final store = PlannerStore()
      ..saveOption(_venue(_line.withChoices([_menu, _package], _menu.id)));
    final original = store.exportJson();
    for (final damage in <void Function(Json)>[
      (j) => j['selectedChoiceId'] = 'missing',
      (j) => j.remove('selectedChoiceId'),
      (j) => j.remove('choices'),
      (j) => j['choices'] = [],
      (j) => j['choices'] = ['invalid'],
      (j) => j['choices'][1]['id'] = _menu.id,
      (j) => j['choices'][1]['name'] = ' ',
      (j) => j['choices'][1]['amount'] = -1,
      (j) => j['choices'][1]['perGuest'] = 'true',
      (j) => j['amount'] = 1,
    ]) {
      final broken = jsonDecode(original) as Json;
      damage(broken['options'][0]['items'][0] as Json);
      expect(() => store.restore(jsonEncode(broken)), throwsFormatException);
      expect(store.exportJson(), original);
    }
    for (final invalid in [double.nan, double.infinity, -0.1, 1e11]) {
      expect(
        () => _line.withChoices([_menu.copyWith(amount: invalid)], _menu.id),
        throwsArgumentError,
      );
    }
  });
}
