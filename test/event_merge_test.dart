import 'dart:convert';

import 'package:everafter/events/merge.dart';
import 'package:everafter/planner.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

PlannerStore _copy(PlannerStore store) =>
    PlannerStore()..restore(store.exportJson(), persist: false);

PlannerStore _merge(
  PlannerStore base,
  PlannerStore local,
  PlannerStore remote,
) {
  final snapshot = mergeEventPlans(
    base: base.exportJson(),
    local: local.exportJson(),
    remote: remote.exportJson(),
  );
  final merged = PlannerStore()..restore(snapshot, persist: false);
  expect(merged.exportJson(), snapshot);
  return merged;
}

void _conflict(PlannerStore base, PlannerStore local, PlannerStore remote) {
  for (final (mine, theirs) in [(local, remote), (remote, local)]) {
    expect(() => _merge(base, mine, theirs), throwsA(isA<EventConflict>()));
  }
}

const _first = CostChoice(
  id: 'q1',
  name: 'Hall',
  amount: 200,
  perGuest: false,
  isExample: true,
);
const _second = CostChoice(
  id: 'q2',
  name: 'Terrace',
  amount: 50,
  perGuest: true,
);

BudgetOption _venue(String id) => BudgetOption(
  id: id,
  name: id,
  description: '',
  guests: 12,
  items: [
    const CostItem(
      id: 'fee',
      name: 'Hire',
      category: 'Venue',
      amount: 200,
      perGuest: false,
    ).withChoices([_first, _second], _first.id),
  ],
);

WeddingGuest _guest(String id, [GuestSide side = GuestSide.bride]) =>
    WeddingGuest(id: id, name: id, side: side);

List<String> _ids(PlannerStore plan, GuestSide side) =>
    plan.orderedGuests(side).map((g) => g.id).toList();

void main() {
  late PlannerStore base, local, remote;
  setUp(() {
    base = PlannerStore.sample(today: DateTime(2028, 6, 1));
    local = _copy(base);
    remote = _copy(base);
  });

  test('unchanged and identical edits preserve canonical snapshots', () {
    local
      ..setWedding('Reception', DateTime(2029, 7, 2))
      ..saveGuest(_guest('Pat'));
    for (final (a, b) in [(local, base), (base, local), (local, local)]) {
      expect(_merge(base, a, b).exportJson(), local.exportJson());
    }
  });

  test(
    'edits across all five tools combine without overwriting other fields',
    () {
      final task = base.tasks.first, note = base.notes.first;
      final entry = base.events.first, venue = base.selectedOption!;
      local
        ..setBudget(27000, 'USD')
        ..saveOption(venue.copyWith(guests: 115))
        ..saveEvent(entry.copyWith(title: 'Site visit'))
        ..saveTask(task.copyWith(done: true))
        ..saveNote(
          note.copyWith(body: 'Bring swatches', updated: DateTime(2028, 6, 8)),
        )
        ..saveGuest(_guest('A'));
      remote
        ..saveOption(venue.copyWith(description: 'Rain plan included'))
        ..saveEvent(entry.copyWith(description: 'Meet by the entrance'))
        ..saveTask(task.copyWith(due: null))
        ..saveNote(note.copyWith(title: 'Decor', updated: DateTime(2028, 6, 7)))
        ..saveGuest(_guest('B'));
      final merged = _merge(base, local, remote);
      expect(merged.budget, 27000);
      expect(merged.selectedOption!.guests, 115);
      expect(merged.selectedOption!.description, 'Rain plan included');
      expect(merged.events.first.title, 'Site visit');
      expect(merged.events.first.description, 'Meet by the entrance');
      expect(merged.tasks.first.done, isTrue);
      expect(merged.tasks.first.due, isNull);
      expect(merged.notes.first.title, 'Decor');
      expect(merged.notes.first.body, 'Bring swatches');
      expect(merged.notes.first.updated, DateTime(2028, 6, 8));
      expect(merged.guests.map((g) => g.id), ['B', 'A']);
      // A retry after a lost acknowledgment does not duplicate the additions.
      expect(_merge(base, local, merged).exportJson(), merged.exportJson());
    },
  );

  test('distinct changes to the same text or budget need a choice', () {
    local.saveNote(base.notes.first.copyWith(body: 'A'));
    remote.saveNote(base.notes.first.copyWith(body: 'B'));
    _conflict(base, local, remote);
    _conflict(
      base,
      _copy(base)..setBudget(200, 'USD'),
      _copy(base)..setBudget(300, 'USD'),
    );
  });

  test('delete versus edit conflicts while independent removals combine', () {
    final one = base.tasks.first, two = base.tasks.last;
    local.deleteTask(one.id);
    remote.deleteTask(two.id);
    expect(_merge(base, local, remote).tasks.map((t) => t.id), [
      base.tasks[1].id,
    ]);
    remote.saveTask(one.copyWith(done: true));
    _conflict(base, local, remote);
  });

  test('differing additions with a colliding ID are never combined', () {
    local.saveGuest(_guest('A'));
    remote.saveGuest(_guest('A').copyWith(name: 'Different'));
    _conflict(base, local, remote);
  });

  test('a rename combines with setting or removing the main calendar date', () {
    final date = DateTime(2028, 7, 1);
    local.setWedding('Dinner', null);
    remote.setWedding(base.weddingName, date);
    final added = _merge(base, local, remote);
    expect(added.weddingName, 'Dinner');
    expect(added.weddingDate, date);
    expect(added.events.last.title, 'Dinner');
    expect(added.events.last.start, date);
    final removed = _merge(
      added,
      _copy(added)..deleteEvent(added.events.last.id),
      _copy(added)..setWedding('Gala', date),
    );
    expect(removed.weddingName, 'Gala');
    expect(removed.weddingDate, isNull);
    expect(removed.events.length, base.events.length);
  });

  test('rejects a merged time range that ends before it starts', () {
    final event = base.events.first;
    local.saveEvent(
      event.copyWith(start: event.start.add(const Duration(minutes: 40))),
    );
    remote.saveEvent(
      event.copyWith(end: event.start.add(const Duration(minutes: 20))),
    );
    _conflict(base, local, remote);
  });

  test('independent guest reorders, new arrivals and stars survive', () {
    final plan = PlannerStore()
      ..saveGuest(_guest('A'))
      ..saveGuest(_guest('D', GuestSide.groom))
      ..saveGuest(_guest('B'))
      ..saveGuest(_guest('E', GuestSide.groom))
      ..saveGuest(_guest('C'));
    local = _copy(plan)
      ..reorderGuest('C', relativeToId: 'A', after: false)
      ..setGuestStarred('D', true);
    remote = _copy(plan)
      ..reorderGuest('E', relativeToId: 'D', after: false)
      ..saveGuest(_guest('D', GuestSide.groom).copyWith(additionalGuests: 3))
      ..saveGuest(_guest('AA'));
    final merged = _merge(plan, local, remote);
    expect(_ids(merged, GuestSide.bride), ['C', 'A', 'B', 'AA']);
    expect(_ids(merged, GuestSide.groom), ['E', 'D']);
    expect(merged.likelyGuestCount, 4);
  });

  test('conflicting orders on one side require a choice', () {
    final plan = PlannerStore()
      ..importGuests([_guest('A'), _guest('B'), _guest('C')]);
    local = _copy(plan)..reorderGuest('B', relativeToId: 'A', after: false);
    remote = _copy(plan)..reorderGuest('C', relativeToId: 'A', after: false);
    _conflict(plan, local, remote);
  });

  test('a first drag may match the raw insertion order', () {
    final plan = PlannerStore()
      ..importGuests([_guest('C'), _guest('A'), _guest('B')]);
    expect(_ids(plan, GuestSide.bride), ['A', 'B', 'C']);
    local = _copy(plan)..reorderGuest('C', relativeToId: 'A', after: false);
    remote = _copy(plan)..reorderGuest('B', relativeToId: 'A', after: false);
    _conflict(plan, local, remote);
  });

  test('moving a guest to the opposite side retains the partner’s edit', () {
    final plan = PlannerStore()
      ..importGuests([
        _guest('A'),
        _guest('D', GuestSide.groom),
        _guest('C', GuestSide.groom),
      ], replace: true);
    final moved = plan.guests.first;
    local = _copy(plan)..saveGuest(moved.copyWith(side: GuestSide.groom));
    remote = _copy(plan)..saveGuest(moved.copyWith(starred: true));
    final merged = _merge(plan, local, remote);
    expect(_ids(merged, GuestSide.groom), ['D', 'C', 'A']);
    expect(merged.likelyGuestCount, 1);
  });

  test('adding different first venues keeps both and a valid selection', () {
    final empty = PlannerStore();
    final merged = _merge(
      empty,
      _copy(empty)..saveOption(_venue('one')),
      _copy(empty)..saveOption(_venue('two')),
    );
    expect(merged.options.map((option) => option.id), ['two', 'one']);
    expect(merged.selectedOptionId, 'one');
  });

  test('each selection stays local until its venue is removed', () {
    local.selectOption('willow');
    remote.selectOption('seaside');
    expect(_merge(base, local, remote).selectedOptionId, 'willow');
    expect(_merge(base, remote, local).selectedOptionId, 'seaside');
    remote.deleteOption('willow');
    expect(_merge(base, local, remote).selectedOptionId, 'glass');
    expect(_merge(base, remote, local).selectedOptionId, 'seaside');
    local.saveOption(local.selectedOption!.copyWith(guests: 40));
    _conflict(base, local, remote);
  });

  test('budget order and independent edits merge by ID', () {
    local
      ..selectOption('seaside')
      ..reorderOption('seaside', relativeToId: 'glass', after: false)
      ..reorderItem('glass', 'glass-0', relativeToId: 'glass-4', after: true);
    final glass = remote.selectedOption!;
    remote.saveOption(
      glass.copyWith(
        items: [
          glass.items.first.copyWith(amount: 1234),
          ...glass.items.skip(1),
          glass.items.last.copyWith(id: 'new'),
        ],
      ),
    );
    final merged = _merge(base, local, remote);
    expect(merged.selectedOptionId, 'seaside');
    expect(merged.options.map((o) => o.id), ['seaside', 'glass', 'willow']);
    final items = merged.options[1].items;
    expect(items[4].id, 'glass-0');
    expect(items[4].amount, 1234);
    expect(items.last.id, 'new');
    remote.reorderOption('willow', relativeToId: 'glass', after: false);
    _conflict(base, local, remote);
  });

  test('line item copies survive concurrent quote and guest count edits', () {
    final hall = _venue('hall');
    final garden = _venue('garden');
    final plan = PlannerStore()
      ..saveOption(hall.copyWith(items: [hall.items.single.selectChoice('q2')]))
      ..saveOption(garden);
    local = _copy(plan)..selectDisplayCurrency('EUR');
    final duplicate = local.copyItem('hall', 'fee')!;
    final copied = local.copyItem('hall', 'fee', toOptionId: 'garden')!;
    remote = _copy(plan)
      ..selectOption('garden')
      ..saveOption(hall)
      ..saveOption(garden.copyWith(guests: 24));

    final merged = _merge(plan, local, remote);
    expect(merged.selectedOptionId, 'hall');
    expect(merged.displayCurrencyCode, 'EUR');
    final source = merged.options.first.items;
    expect(source.map((item) => item.id), ['fee', duplicate.id]);
    expect(source.first.selectedChoiceId, 'q1');
    expect(source.last.toJson(), duplicate.toJson());
    final target = merged.options.last;
    expect(target.guests, 24);
    expect(target.items.map((item) => item.id), ['fee', copied.id]);
    expect(target.items.last.toJson(), copied.toJson());
    expect(target.total, 200 + 24 * 50);
    // Retrying after a lost acknowledgement must not create extra copies.
    expect(_merge(plan, local, merged).exportJson(), merged.exportJson());
  });

  test('quote price changes combine with selecting a different quote', () {
    final venue = _venue('room');
    final item = venue.items.single;
    final plan = PlannerStore()..saveOption(venue);
    local = _copy(plan)
      ..saveOption(venue.copyWith(items: [item.selectChoice('q2')]));
    remote = _copy(plan)
      ..saveOption(
        venue.copyWith(
          items: [
            item.withChoices([
              _first.copyWith(amount: 400),
              _second.copyWith(amount: 30),
              _second.copyWith(id: 'q3'),
            ], 'q1'),
          ],
        ),
      );
    final result = _merge(plan, local, remote).selectedOption!;
    expect(result.items.single.choices.map((q) => q.amount), [400, 30, 50]);
    expect(result.items.single.selectedChoiceId, 'q2');
    expect(result.items.single.isExample, isFalse);
    expect(result.total, 360);
  });

  test('two additions stay in their own positions within a line item', () {
    final venue = _venue('room');
    final item = venue.items.single;
    final plan = PlannerStore()..saveOption(venue);
    local = _copy(plan)
      ..saveOption(
        venue.copyWith(
          items: [
            item.withChoices([
              _first,
              _first.copyWith(id: 'q3'),
              _second,
            ], 'q1'),
          ],
        ),
      );
    remote = _copy(plan)
      ..saveOption(
        venue.copyWith(
          items: [
            item.withChoices([
              _first,
              _second,
              _second.copyWith(id: 'q4'),
            ], 'q1'),
          ],
        ),
      );
    final result = _merge(plan, local, remote).selectedOption!.items.single;
    expect(result.choices.map((q) => q.id), ['q1', 'q3', 'q2', 'q4']);
  });

  test('a removed quote cannot be selected by the other editor', () {
    final venue = _venue('room');
    final item = venue.items.single;
    final plan = PlannerStore()..saveOption(venue);
    local = _copy(plan)
      ..saveOption(venue.copyWith(items: [item.selectChoice('q2')]));
    remote = _copy(plan)
      ..saveOption(
        venue.copyWith(
          items: [
            item.withChoices([_first], 'q1'),
          ],
        ),
      );
    _conflict(plan, local, remote);
  });

  test('the unit of a price cannot change underneath a new amount', () {
    final venue = base.selectedOption!;
    final item = venue.items.first;
    local.saveOption(venue.copyWith(items: [item.copyWith(amount: 500)]));
    remote.saveOption(venue.copyWith(items: [item.copyWith(perGuest: true)]));
    _conflict(base, local, remote);
  });

  test('photo removal and insertion of a new line item combine', () async {
    final venue = base.selectedOption!;
    await base.setVenuePhoto(
      venue.id,
      base64Encode(img.encodeJpg(img.Image(width: 2, height: 2))),
    );
    local = _copy(base);
    await local.setVenuePhoto(venue.id, null);
    remote = _copy(base);
    remote.saveOption(
      remote.selectedOption!.copyWith(
        items: [
          ...venue.items,
          venue.items.first.copyWith(id: 'new'),
        ],
      ),
    );
    final result = _merge(base, local, remote).selectedOption!;
    expect(result.photoBase64, isNull);
    expect(result.items.last.id, 'new');
  });

  test('each device keeps its own rates during concurrent edits', () {
    base.toggleFavoriteCurrency('GBP');
    local = _copy(base)
      ..toggleFavoriteCurrency('GBP')
      ..toggleFavoriteCurrency('EUR')
      ..selectDisplayCurrency('EUR', rate: .9)
      ..selectDisplayCurrency('USD');
    remote = _copy(base)
      ..toggleFavoriteCurrency('CAD')
      ..selectDisplayCurrency('EUR', rate: .8)
      ..selectDisplayCurrency('CAD', rate: 1.3);
    final merged = _merge(base, local, remote);
    expect(merged.favoriteCurrencies, ['EUR']);
    expect(merged.displayCurrencyCode, 'USD');
    final other = _merge(base, remote, local);
    expect(other.favoriteCurrencies, ['GBP', 'CAD']);
    expect(other.displayCurrencyCode, 'CAD');
    expect(merged.rateFor('EUR'), .9);
    expect(merged.hasCustomRate('CAD'), isFalse);
    expect(other.rateFor('EUR'), .8);
    expect(other.rateFor('CAD'), 1.3);
    final replacement = _copy(base)..setBudget(5000, 'GBP');
    final replaced = _merge(base, local, replacement);
    expect(replaced.currencyCode, 'GBP');
    expect(replaced.hasCustomRate('EUR'), isFalse);
    local.setBudget(2000, 'USD');
    _conflict(base, local, replacement);
  });

  test('a rate reset affects only the editor who reset it', () {
    final legacy = PlannerStore()
      ..setBudget(100, 'ZZZ')
      ..selectDisplayCurrency('USD', rate: .25);
    final updated = _copy(legacy)..resetRate('USD');
    final merged = _merge(legacy, legacy, updated);
    expect(merged.displayCurrencyCode, 'USD');
    expect(merged.rateFor('USD'), .25);
    final reset = _merge(legacy, updated, legacy);
    expect(reset.displayCurrencyCode, 'ZZZ');
    expect(reset.rateFor('USD'), isNull);
  });

  test('corrupt data never becomes a valid replacement by falling back', () {
    final original = base.exportJson();
    for (final payload in [
      'invalid',
      jsonEncode(jsonDecode(original)..['version'] = 2),
      jsonEncode(jsonDecode(original)..['weddingDate'] = '2027-06-22'),
      jsonEncode(jsonDecode(original)..['budget'] = -1),
    ]) {
      expect(
        () => mergeEventPlans(base: original, local: original, remote: payload),
        throwsA(isA<EventConflict>()),
      );
    }
  });
}
