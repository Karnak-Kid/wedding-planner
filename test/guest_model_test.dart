import 'dart:convert';

import 'package:everafter/planner.dart';
import 'package:flutter_test/flutter_test.dart';

const a = WeddingGuest(
  id: 'a',
  name: 'نور',
  side: GuestSide.bride,
  additionalGuests: 2,
);
const b = WeddingGuest(id: 'b', name: 'Sam', side: GuestSide.groom);
const c = WeddingGuest(
  id: 'c',
  name: 'Sam',
  side: GuestSide.bride,
  additionalGuests: 3,
);
const moved = WeddingGuest(
  id: 'a',
  name: 'نور',
  side: GuestSide.groom,
  additionalGuests: 1,
);

void main() {
  test(
    'counts every party member on its side without changing venue estimates',
    () {
      final plan = PlannerStore.sample();
      final venues = jsonDecode(plan.exportJson())['options'];
      expect(plan.guests, isEmpty);
      expect(plan.totalGuestCount, 0);
      plan
        ..saveGuest(a)
        ..saveGuest(b)
        ..saveGuest(c);
      expect(plan.guestCount(GuestSide.bride), 7);
      expect(plan.guestCount(GuestSide.groom), 1);
      expect(plan.totalGuestCount, 8);
      plan
        ..saveGuest(moved)
        ..removeGuest(b.id);
      expect(plan.guests.map((guest) => guest.id), ['a', 'c']);
      expect(plan.guestCount(GuestSide.bride), 4);
      expect(plan.guestCount(GuestSide.groom), 2);
      expect(plan.totalGuestCount, 6);
      expect(jsonDecode(plan.exportJson())['options'], venues);
      expect(() => plan.guests.add(b), throwsUnsupportedError);
    },
  );

  test(
    'merge updates by name and side, preserving unrelated guests and positions',
    () async {
      final snapshots = <String>[];
      final plan = PlannerStore(writer: (s) async => snapshots.add(s))
        ..setWedding('June celebration', null)
        ..importGuests([a, b]);
      await plan.saved;
      snapshots.clear();
      const updated = WeddingGuest(
        id: 'csv-a',
        name: 'نور',
        side: GuestSide.bride,
        additionalGuests: 1,
      );
      plan.importGuests([c, updated]);
      await plan.saved;
      expect(snapshots, hasLength(1));
      expect(plan.guests.map((g) => g.id), ['a', 'b', 'c']);
      expect(plan.guestCount(GuestSide.groom), 1);
      expect(plan.totalGuestCount, 7);
      plan.importGuests([c, updated]); // Same CSV imported again.
      expect(plan.guests, hasLength(3));
      expect(plan.totalGuestCount, 7);
      plan.importGuests([c, updated], replace: true);
      expect(plan.guests.map((g) => g.id), ['c', 'csv-a']);
      expect(plan.totalGuestCount, 6);
      plan.importGuests([], replace: true);
      expect(plan.totalGuestCount, 0);
      expect(plan.weddingName, 'June celebration');
      await plan.saved;
    },
  );

  test('a changed side or name adds a new party regardless of internal ID', () {
    final plan = PlannerStore()..saveGuest(a);
    final differentName = WeddingGuest(id: a.id, name: 'Lou', side: a.side);
    plan.importGuests([differentName]);
    plan.importGuests([moved]);
    expect(plan.guests.map((g) => g.name), ['نور', 'Lou', 'نور']);
    expect(plan.guests.map((g) => g.id).toSet(), hasLength(3));
    expect(plan.guests.first.toJson(), a.toJson());
    expect(plan.totalGuestCount, 6);
    plan.importGuests([moved]);
    expect(plan.guests, hasLength(3));
    expect(plan.totalGuestCount, 6);
  });

  test('preview and apply match names across case and repeated whitespace', () {
    final plan = PlannerStore()
      ..saveGuest(
        const WeddingGuest(id: '1', name: 'Mira Ali', side: GuestSide.bride),
      )
      ..saveGuest(
        const WeddingGuest(id: '2', name: 'Mira Ali', side: GuestSide.groom),
      );
    const row = WeddingGuest(
      id: '3',
      name: '  MIRA   ali  ',
      side: GuestSide.bride,
      additionalGuests: 2,
    );
    final before = plan.exportJson();
    final preview = plan.previewGuestImport([row]);
    expect(preview.isResolved, true);
    expect(preview.updated, 1);
    expect(preview.added, 0);
    expect(plan.exportJson(), before);
    plan.importGuests([row]);
    expect(
      plan.guests.map((g) => g.toJson()),
      preview.guests.map((g) => g.toJson()),
    );
    expect(plan.guests.map((g) => g.id), ['1', '2']);
    expect(plan.guestCount(GuestSide.bride), 3);
    expect(plan.guestCount(GuestSide.groom), 1);
    plan.importGuests([row]);
    expect(plan.totalGuestCount, 4);
  });

  test(
    'same-name parties require nonoverlapping choices before any change',
    () {
      WeddingGuest sam(String id, int companions) => WeddingGuest(
        id: id,
        name: 'SAM',
        side: GuestSide.bride,
        additionalGuests: companions,
      );
      final plan = PlannerStore()
        ..importGuests([sam('first', 0), sam('second', 3), b]);
      final before = plan.exportJson();
      final rows = [sam('x', 1), sam('y', 2)];
      final unresolved = plan.previewGuestImport(rows);
      expect(unresolved.choices.keys, [0, 1]);
      expect(unresolved.choices[0]!.map((g) => g.id), ['first', 'second']);
      expect(unresolved.isResolved, false);
      final partial = plan.previewGuestImport(rows, matches: {0: 'second'});
      expect(partial.choices.keys, [0, 1]);
      expect(partial.isResolved, false);
      for (final decisions in <Map<int, String?>>[
        {},
        {0: 'second'},
        {0: 'second', 1: 'second'},
        {0: 'second', 1: b.id},
        {0: 'second', 1: 'first', 2: null},
      ]) {
        expect(
          () => plan.importGuests(rows, matches: decisions),
          throwsFormatException,
        );
        expect(plan.exportJson(), before);
      }
      const decisions = {0: 'second', 1: null};
      final preview = plan.previewGuestImport(rows, matches: decisions);
      expect(preview.isResolved, true);
      expect(preview.updated, 1);
      expect(preview.added, 1);
      plan.importGuests(rows, matches: decisions);
      expect(
        plan.guests.map((g) => g.toJson()),
        preview.guests.map((g) => g.toJson()),
      );
      expect(plan.guests.map((g) => g.id), ['first', 'second', b.id, 'y']);
      expect(plan.guests.map((g) => g.additionalGuests), [0, 1, 0, 2]);
    },
  );

  test('two input rows sharing a name can be kept as separate parties', () {
    const first = WeddingGuest(id: 'first', name: 'Lee', side: GuestSide.bride);
    const other = WeddingGuest(
      id: 'other',
      name: 'Lee',
      side: GuestSide.bride,
      additionalGuests: 2,
    );
    final empty = PlannerStore();
    expect(empty.previewGuestImport([first, other]).choices, isEmpty);
    empty.importGuests([first, other]);
    expect(empty.totalGuestCount, 4);
    final plan = PlannerStore()..saveGuest(first);
    expect(plan.previewGuestImport([first, other]).choices.keys, [0, 1]);
    plan.importGuests([first, other], matches: {0: 'first', 1: null});
    expect(plan.totalGuestCount, 4);
    final replace = plan.previewGuestImport([other, first], replace: true);
    expect(replace.choices, isEmpty);
    expect(replace.guests.map((g) => g.id), ['other', 'first']);
    expect(replace.isResolved, true);
  });

  test('invalid rows and duplicate IDs cannot partially alter or save the guest list', () async {
    final snapshots = <String>[];
    final plan = PlannerStore(writer: (s) async => snapshots.add(s))
      ..saveGuest(a);
    await plan.saved;
    snapshots.clear();
    final before = plan.exportJson();
    for (final row in const [
      WeddingGuest(id: ' ', name: 'Sam', side: GuestSide.groom),
      WeddingGuest(id: 'y', name: ' ', side: GuestSide.groom),
      WeddingGuest(
        id: 'y',
        name: 'Sam',
        side: GuestSide.groom,
        additionalGuests: -1,
      ),
      WeddingGuest(
        id: 'y',
        name: 'Sam',
        side: GuestSide.groom,
        additionalGuests: WeddingGuest.maxAdditionalGuests + 1,
      ),
    ]) {
      expect(() => plan.saveGuest(row), throwsFormatException);
      for (final replace in [false, true]) {
        expect(
          () => plan.importGuests([b, row], replace: replace),
          throwsFormatException,
        );
      }
    }
    expect(() => plan.importGuests([b, b]), throwsFormatException);
    await plan.saved;
    expect(snapshots, isEmpty);
    expect(plan.exportJson(), before);
  });

  test('guest list survives save, reopening and backup restoration', () async {
    final saved = <String>[];
    final plan = PlannerStore.sample(writer: (text) async => saved.add(text));
    plan.importGuests([a, c, b]);
    await plan.saved;
    final reopened = PlannerStore()..restore(saved.last, persist: false);
    expect(reopened.exportJson(), plan.exportJson());
    expect(reopened.totalGuestCount, 8);
    expect(reopened.guests.first.name, 'نور');
    final legacy = jsonDecode(plan.exportJson()) as Map<String, dynamic>
      ..remove('guests');
    reopened.restore(jsonEncode(legacy), persist: false);
    expect(reopened.guests, isEmpty);
    expect(reopened.totalGuestCount, 0);
    expect(jsonDecode(reopened.exportJson())['options'], legacy['options']);
  });

  test('malformed guest JSON leaves existing guests and the rest of the plan intact', () {
    final plan = PlannerStore.sample()..saveGuest(b);
    final before = plan.exportJson();
    for (final invalid in [
      null,
      'A list was expected',
      [null],
      [a.toJson(), a.toJson()],
      [
        {...a.toJson(), 'side': 'other'},
      ],
      [
        {...a.toJson(), 'additionalGuests': 1.5},
      ],
      [
        {...a.toJson(), 'additionalGuests': -1},
      ],
      [
        {...a.toJson(), 'name': ''},
      ],
    ]) {
      final backup = jsonDecode(before) as Map<String, dynamic>
        ..['weddingName'] = 'Unexpected replacement'
        ..['guests'] = invalid;
      expect(() => plan.restore(jsonEncode(backup)), throwsFormatException);
      expect(plan.exportJson(), before);
    }
  });
}
