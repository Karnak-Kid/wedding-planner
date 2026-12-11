import 'dart:convert';

import 'package:everafter/guest_csv.dart';
import 'package:everafter/planner.dart';
import 'package:flutter_test/flutter_test.dart';

const bride = GuestSide.bride;
const groom = GuestSide.groom;

WeddingGuest guest(String id, String name, GuestSide side, [int extras = 0]) =>
    WeddingGuest(id: id, name: name, side: side, additionalGuests: extras);

final parties = [
  guest('z', 'Zoë', bride, 2),
  guest('y', 'Yara', groom),
  guest('b', 'Bella', bride),
  guest('a', 'Ava', bride),
  guest('c', 'Cam', groom, 1),
];

List<String> ids(PlannerStore store, GuestSide side) =>
    store.orderedGuests(side).map((g) => g.id).toList();

void main() {
  test('legacy plans stay alphabetical until a side is actually reordered', () {
    final old = PlannerStore.sample()..importGuests(parties);
    final json = jsonDecode(old.exportJson()) as Map<String, dynamic>;
    json.remove('manualGuestOrder');
    final plan = PlannerStore()..restore(jsonEncode(json), persist: false);
    final before = plan.exportJson();
    var notifications = 0;
    plan.addListener(() => notifications++);
    expect(ids(plan, bride), ['a', 'b', 'z']);
    expect(ids(plan, groom), ['c', 'y']);
    for (final (from, target, after) in [
      ('missing', 'a', false),
      ('a', 'missing', true),
      ('a', 'a', true),
      ('a', 'y', true),
      ('b', 'a', true),
      ('a', 'b', false),
    ]) {
      expect(
        plan.reorderGuest(from, relativeToId: target, after: after),
        isFalse,
      );
    }
    expect(notifications, 0);
    expect(plan.exportJson(), before);
    expect(plan.reorderGuest('z', relativeToId: 'a', after: false), isTrue);
    expect(notifications, 1);
    expect(ids(plan, bride), ['z', 'a', 'b']);
    expect(ids(plan, groom), ['c', 'y']);
    // A new guest goes to the end of a manual list, in name order otherwise.
    plan
      ..saveGuest(guest('x', 'Aaron', bride))
      ..saveGuest(guest('v', 'Abel', groom));
    expect(ids(plan, bride), ['z', 'a', 'b', 'x']);
    expect(ids(plan, groom), ['v', 'c', 'y']);
    expect(jsonDecode(plan.exportJson())['options'], json['options']);
  });

  test(
    'persisting a drag preserves IDs, companions, counts and duplicate names',
    () async {
      final writes = <String>[];
      final plan = PlannerStore(writer: (s) async => writes.add(s))
        ..importGuests([
          guest('b', 'Alex', bride, 2),
          guest('a', 'Alex', bride),
          ...parties.where((g) => g.side == groom),
        ]);
      await plan.saved;
      writes.clear();
      final initial = ids(plan, bride);
      final raw = {for (final g in plan.guests) g.id: g.toJson()};
      expect(
        plan.reorderGuest(
          initial.first,
          relativeToId: initial.last,
          after: true,
        ),
        isTrue,
      );
      await plan.saved;
      expect(writes, hasLength(1));
      final restored = PlannerStore()..restore(writes.single, persist: false);
      expect(ids(restored, bride), initial.reversed);
      expect(ids(restored, groom), ids(plan, groom));
      expect(restored.guestCount(bride), 4);
      expect(restored.guestCount(groom), 3);
      expect(restored.totalGuestCount, 7);
      expect({for (final g in restored.guests) g.id: g.toJson()}, raw);
      expect(restored.exportJson(), writes.single);
    },
  );

  test(
    'renames keep manual positions and side changes append at the destination',
    () {
      final plan = PlannerStore()
        ..importGuests(parties)
        ..reorderGuest('b', relativeToId: 'z', after: true)
        ..reorderGuest('y', relativeToId: 'c', after: false);
      expect(ids(plan, bride), ['a', 'z', 'b']);
      plan.saveGuest(guest('b', 'Aaron', bride, 1));
      expect(ids(plan, bride), ['a', 'z', 'b']);
      plan.saveGuest(guest('a', 'Ava', groom, 1));
      expect(ids(plan, groom), ['y', 'c', 'a']);
      expect(ids(plan, bride), ['z', 'b']);
      plan
        ..removeGuest('z')
        ..saveGuest(guest('z', 'Zoë', bride));
      expect(ids(plan, bride), ['b', 'z']);
    },
  );

  test('merge preserves custom positions, replace adopts CSV order and CSV round-trips', () {
    final plan = PlannerStore()
      ..importGuests(parties)
      ..reorderGuest('z', relativeToId: 'a', after: false)
      ..reorderGuest('y', relativeToId: 'c', after: false);
    plan.importGuests([
      guest('csv-z', 'Zoë', bride, 4),
      guest('csv-c', 'Cam', groom, 2),
      guest('k', 'Katy', bride),
      guest('p', 'Pia', groom),
    ]);
    expect(ids(plan, bride), ['z', 'a', 'b', 'k']);
    expect(ids(plan, groom), ['y', 'c', 'p']);
    final before = plan.exportJson();
    final rows = decodeGuestCsv(encodeGuestCsv(plan.guestsForExport));
    expect(rows.map((g) => g.name), plan.guestsForExport.map((g) => g.name));
    plan.importGuests(rows);
    expect(plan.exportJson(), before);
    final clone = PlannerStore()..importGuests(rows, replace: true);
    for (final side in GuestSide.values) {
      expect(
        clone.orderedGuests(side).map((g) => (g.name, g.additionalGuests)),
        plan.orderedGuests(side).map((g) => (g.name, g.additionalGuests)),
      );
    }
    plan.importGuests([], replace: true);
    expect(plan.guestsForExport, isEmpty);
    expect(jsonDecode(plan.exportJson()), isNot(contains('manualGuestOrder')));
  });

  test('anchor moves leave hidden guests in their original relative order', () {
    final plan = PlannerStore()..importGuests(parties);
    // A filter shows only Ava and Zoë. Bella keeps her place relative to Ava.
    plan.reorderGuest('z', relativeToId: 'a', after: false);
    expect(ids(plan, bride), ['z', 'a', 'b']);
  });

  test('invalid order metadata cannot partially restore a backup', () {
    final plan = PlannerStore()..importGuests(parties);
    final before = plan.exportJson();
    for (final bad in [
      null,
      'groom',
      [1],
      ['bride', 'bride'],
      ['wrong'],
    ]) {
      final invalid = jsonDecode(before) as Map<String, dynamic>
        ..['weddingName'] = 'Incorrect'
        ..['manualGuestOrder'] = bad;
      expect(() => plan.restore(jsonEncode(invalid)), throwsFormatException);
      expect(plan.exportJson(), before);
    }
  });
}
