import 'package:everafter/events/merge.dart';
import 'package:everafter/planner.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('duplicate inserts a new row immediately below the original', () {
    final store = PlannerStore.sample();
    final before = store.selectedOption!;
    final original = before.items[2];
    final copy = store.copyItem(before.id, original.id)!;

    expect(copy.id, isNot(original.id));
    expect(copy.toJson(), {...original.toJson(), 'id': copy.id});
    expect(store.selectedOption!.items, [...before.items]..insert(3, copy));
    expect(store.selectedOption!.total, before.total + original.amount);
    expect(() => store.selectedOption!.items.clear(), throwsUnsupportedError);
  });

  test(
    'copy saves independent quotes at the destination guest count',
    () async {
      final writes = <String>[];
      final store = PlannerStore.sample(writer: (s) async => writes.add(s))
        ..selectDisplayCurrency('EGP', rate: 49.23);
      final source = store.selectedOption!;
      final target = store.options.last;
      final line = source.items[1].withChoices([
        const CostChoice(
          id: 'fixed',
          name: 'Set menu',
          amount: 500,
          perGuest: false,
        ),
        CostChoice(
          id: 'guest',
          name: 'Catering',
          amount: store.toBase(10000),
          perGuest: true,
        ),
      ], 'guest');
      store.saveOption(source.copyWith(items: [line]));
      await store.saved;
      writes.clear();
      final copy = store.copyItem(source.id, line.id, toOptionId: target.id)!;
      await store.saved;

      expect(store.selectedOption!.items.single, same(line));
      expect(store.options.last.items, [...target.items, copy]);
      expect(copy.id, isNot(line.id));
      expect(copy.choices.map((q) => q.id), isNot(contains('fixed')));
      expect(copy.choices.map((q) => q.id), isNot(contains('guest')));
      expect(copy.selectedChoiceId, copy.choices.last.id);
      expect(copy.amount, line.amount);
      expect(copy.selectChoice(copy.choices.first.id).amount, 500);
      expect(
        store.options.last.total,
        target.total + line.totalFor(target.guests),
      );
      expect(
        store.toDisplay(copy.totalFor(target.guests)),
        10000 * target.guests,
      );

      final restored = PlannerStore()..restore(writes.single);
      expect(restored.selectedOptionId, source.id);
      expect(restored.displayCurrencyCode, 'EGP');
      expect(restored.displayRate, 49.23);
      expect(restored.options.last.items.last.toJson(), copy.toJson());
    },
  );

  test('a missing source, row or destination leaves the plan untouched', () {
    final store = PlannerStore.sample();
    final before = store.exportJson();
    var changes = 0;
    store.addListener(() => changes++);
    expect(store.copyItem('gone', 'glass-0', toOptionId: 'seaside'), isNull);
    expect(store.copyItem('glass', 'gone', toOptionId: 'seaside'), isNull);
    expect(store.copyItem('glass', 'glass-0', toOptionId: 'gone'), isNull);
    expect(store.exportJson(), before);
    expect(changes, 0);
  });

  test('simultaneous copies merge without changing either editor’s view', () {
    final local = PlannerStore.sample();
    final base = local.exportJson();
    final remote = PlannerStore()
      ..restore(base)
      ..selectOption('seaside');
    final mine = local.copyItem('glass', 'glass-1', toOptionId: 'seaside')!;
    final theirs = remote.copyItem('glass', 'glass-1', toOptionId: 'seaside')!;
    expect(mine.id, isNot(theirs.id));
    final merged = mergeEventPlans(
      base: base,
      local: local.exportJson(),
      remote: remote.exportJson(),
    );
    local.restore(merged);
    expect(local.selectedOptionId, 'glass');
    expect(remote.selectedOptionId, 'seaside');
    expect(
      local.options.last.items.map((item) => item.id),
      containsAll([mine.id, theirs.id]),
    );
  });
}
