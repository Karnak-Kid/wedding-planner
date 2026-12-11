import 'dart:convert';

import 'package:everafter/planner.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('backup round trip includes every section and the selected budget', () {
    final store = PlannerStore.sample(today: DateTime(2027, 5, 12))
      ..selectOption('willow')
      ..setWedding('Summer wedding', DateTime(2028, 6, 17));
    final restored = PlannerStore()..restore(store.exportJson());
    expect(restored.exportJson(), store.exportJson());
    expect(
      restored.events.where((e) => e.title == 'Summer wedding').single.allDay,
      isTrue,
    );
    expect(restored.notes.length, 2);
  });
  test('invalid backup preserves existing workspace', () {
    final store = PlannerStore.sample();
    final original = store.exportJson();
    final j = jsonDecode(original);
    j['tasks'][0]['title'] = null;
    expect(() => store.restore(jsonEncode(j)), throwsA(anything));
    expect(store.exportJson(), original);
  });
  test('save queue preserves the last edit after write failures', () async {
    final writes = <String>[];
    var fail = true;
    final store = PlannerStore(
      writer: (json) async {
        if (fail) throw StateError('disk unavailable');
        await Future<void>.delayed(const Duration(milliseconds: 2));
        writes.add(json);
      },
    );
    store.setBudget(10000, 'GBP');
    await store.saved;
    expect(store.storageError, isNotNull);
    fail = false;
    store.setBudget(25000, 'USD');
    store.setBudget(32000, 'USD');
    await store.saved;
    expect(store.storageError, isNull);
    expect(jsonDecode(writes.last)['budget'], 32000);
    expect(store.saving, isFalse);
  });
  test('fractional currency stays precise with per-guest prices', () {
    const costs = [
      CostItem(
        id: 'a',
        name: 'Dinner',
        category: 'Food',
        amount: 19.99,
        perGuest: true,
      ),
      CostItem(
        id: 'b',
        name: 'Setup',
        category: 'Food',
        amount: 10.01,
        perGuest: false,
      ),
    ];
    const option = BudgetOption(
      id: 'v',
      name: 'Venue',
      description: '',
      guests: 3,
      items: costs,
    );
    expect(option.total, 69.98);
    expect(option.copyWith(guests: 2).total, 49.99);
  });
  test(
    'changing and deleting the wedding calendar event keeps settings aligned',
    () {
      final s = PlannerStore()
        ..setWedding('Our wedding', DateTime(2028, 3, 12));
      final event = s.events.single;
      expect(event.end, DateTime(2028, 3, 13));
      s.saveEvent(
        event.copyWith(
          start: DateTime(2028, 3, 18),
          end: DateTime(2028, 3, 19),
        ),
      );
      expect(s.weddingDate, DateTime(2028, 3, 18));
      s.deleteEvent(event.id);
      expect(s.weddingDate, isNull);
      s.setWedding('Our wedding', DateTime(2028, 3, 25));
      s.setWedding('Our wedding', null);
      expect(s.events, isEmpty);
    },
  );
}
