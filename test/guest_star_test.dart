import 'dart:convert';

import 'package:everafter/guest_csv.dart';
import 'package:everafter/planner.dart';
import 'package:flutter_test/flutter_test.dart';

const maya = WeddingGuest(
  id: 'm',
  name: 'Maya',
  side: GuestSide.bride,
  additionalGuests: 2,
);
const omar = WeddingGuest(id: 'o', name: 'Omar', side: GuestSide.groom);

void main() {
  test('starring counts named guests plus companions without changing other totals or order', () async {
    final snapshots = <String>[];
    final store = PlannerStore(writer: (s) async => snapshots.add(s))
      ..saveGuest(maya)
      ..saveGuest(omar);
    await store.saved;
    expect(store.totalGuestCount, 4);
    expect(store.likelyGuestCount, 0);
    snapshots.clear();
    store
      ..setGuestStarred(maya.id, true)
      ..setGuestStarred(maya.id, true)
      ..setGuestStarred('missing', true)
      ..setGuestStarred(omar.id, false);
    await store.saved;
    expect(snapshots, hasLength(1));
    expect(store.likelyGuestCount, 3);
    expect(store.guestCount(GuestSide.bride), 3);
    expect(store.guestCount(GuestSide.groom), 1);
    store.setGuestStarred(omar.id, true);
    expect(store.likelyGuestCount, 4);
    expect(store.guests.map((g) => g.id), ['m', 'o']);
    store.setGuestStarred(maya.id, false);
    expect(store.likelyGuestCount, 1);
    expect(store.totalGuestCount, 4);
    store.removeGuest(omar.id);
    expect(store.likelyGuestCount, 0);
    expect(store.totalGuestCount, 3);
    await store.saved;
  });

  test(
    'changing a starred guest updates likely attendance and keeps manual order',
    () {
      final store = PlannerStore()
        ..saveGuest(maya)
        ..saveGuest(omar)
        ..setGuestStarred(maya.id, true);
      final edited = store.guests.first.copyWith(
        side: GuestSide.groom,
        name: 'May',
        additionalGuests: 4,
      );
      store.saveGuest(edited);
      expect(store.likelyGuestCount, 5);
      expect(store.guestCount(GuestSide.bride), 0);
      expect(store.guestCount(GuestSide.groom), 6);
      store.reorderGuest(omar.id, relativeToId: maya.id, after: false);
      store.setGuestStarred(omar.id, true);
      expect(store.orderedGuests(GuestSide.groom).map((g) => g.id), ['o', 'm']);
      expect(store.likelyGuestCount, 6);
    },
  );

  test('backup restores stars, accepts older plans, and rejects malformed flags atomically', () async {
    final writes = <String>[];
    final source = PlannerStore(writer: (s) async => writes.add(s))
      ..saveGuest(maya)
      ..setGuestStarred(maya.id, true)
      ..saveGuest(omar);
    await source.saved;
    final reopened = PlannerStore()..restore(writes.last, persist: false);
    expect(reopened.likelyGuestCount, 3);
    expect(reopened.guests.where((g) => g.starred).single.id, maya.id);
    final current = reopened.exportJson();
    for (final invalid in [null, 'true', 1]) {
      final bad = jsonDecode(current) as Map<String, dynamic>;
      bad['guests'][0]['starred'] = invalid;
      expect(() => reopened.restore(jsonEncode(bad)), throwsFormatException);
      expect(reopened.exportJson(), current);
    }
    final legacy = jsonDecode(current) as Map<String, dynamic>;
    legacy['guests'][0].remove('starred');
    legacy['guests'][1]['starred'] = false;
    reopened.restore(jsonEncode(legacy), persist: false);
    expect(reopened.likelyGuestCount, 0);
    expect(reopened.totalGuestCount, 4);
  });

  test('three-column CSV merges retain local stars, including explicitly chosen duplicate names', () {
    final store = PlannerStore()
      ..saveGuest(maya.copyWith(starred: true))
      ..saveGuest(omar);
    final changed = decodeGuestCsv(
      'name,side,additional_guests\nMAYA,bride,4\nAva,groom,2',
    );
    store.importGuests(changed);
    expect(store.likelyGuestCount, 5);
    expect(store.guests.where((g) => g.starred).single.id, maya.id);
    const otherMaya = WeddingGuest(
      id: 'm2',
      name: 'Maya',
      side: GuestSide.bride,
    );
    store.saveGuest(otherMaya);
    final duplicates = decodeGuestCsv(
      'name,side,additional_guests\nMaya,bride,8\nMaya,bride,1',
    );
    final matches = {0: otherMaya.id, 1: maya.id};
    final preview = store.previewGuestImport(duplicates, matches: matches);
    expect(preview.guests.where((g) => g.starred).single.id, maya.id);
    expect(store.likelyGuestCount, 5);
    store.importGuests(duplicates, matches: matches);
    expect(store.likelyGuestCount, 2);
    expect(store.guests.where((g) => g.starred).single.id, maya.id);
    store.importGuests(changed, replace: true);
    expect(store.likelyGuestCount, 0);
    expect(store.totalGuestCount, 8);
  });

  test('explicit and blank CSV stars apply per named guest and side', () {
    final store = PlannerStore()
      ..saveGuest(maya.copyWith(starred: true))
      ..saveGuest(omar.copyWith(starred: true));
    final rows = decodeGuestCsv(
      'name,side,additional_guests,likely_to_come\n'
      ' MAYA ,bride,3,nO\n'
      'Maya,groom,2,yes\n'
      'Omar,groom,1,   \n'
      'Zia,bride,8,',
    );
    final before = store.exportJson();
    final preview = store.previewGuestImport(rows);
    expect((preview.updated, preview.added), (2, 2));
    expect(
      preview.guests.where((g) => g.starred).map((g) => g.id),
      unorderedEquals([omar.id, rows[1].id]),
    );
    expect(store.exportJson(), before);
    store.importGuests(rows);
    expect(store.guests.singleWhere((g) => g.id == maya.id).starred, isFalse);
    expect(store.likelyGuestCount, 5);
    expect(store.totalGuestCount, 18);
    final archive = encodeGuestCsv(store.guestsForExport);
    final fresh = PlannerStore()
      ..importGuests(decodeGuestCsv(archive), replace: true);
    expect(fresh.likelyGuestCount, 5);
    expect(fresh.totalGuestCount, 18);
    expect(encodeGuestCsv(fresh.guestsForExport), archive);
    store.importGuests(rows, replace: true);
    expect(store.likelyGuestCount, 3);
    expect(store.guests.singleWhere((g) => g.name == 'Omar').starred, isFalse);
  });

  test('ambiguous matches assign CSV stars only to the chosen names', () {
    const second = WeddingGuest(
      id: 'other',
      name: 'Maya',
      side: GuestSide.bride,
    );
    final store = PlannerStore()
      ..saveGuest(maya.copyWith(starred: true))
      ..saveGuest(second)
      ..saveGuest(omar);
    final rows = decodeGuestCsv(
      'name,side,additional_guests,likely_to_come\n'
      'Maya,bride,1,true\n'
      'maya,bride,4,false\n'
      'Maya,bride,2,yes',
    );
    final before = store.exportJson();
    expect(store.previewGuestImport(rows).isResolved, isFalse);
    expect(() => store.importGuests(rows), throwsFormatException);
    expect(store.exportJson(), before);
    final matches = {0: second.id, 1: maya.id, 2: null};
    final preview = store.previewGuestImport(rows, matches: matches);
    expect((preview.updated, preview.added), (2, 1));
    expect(
      preview.guests.where((g) => g.starred).map((g) => g.id),
      unorderedEquals([second.id, rows.last.id]),
    );
    expect(store.exportJson(), before);
    store.importGuests(rows, matches: matches);
    expect(store.guests.singleWhere((g) => g.id == maya.id).starred, isFalse);
    expect(store.likelyGuestCount, 5);
    expect(store.totalGuestCount, 11);
  });

  test('invalid likely attendance rejects every row before applying edits', () {
    final store = PlannerStore()..saveGuest(maya.copyWith(starred: true));
    final before = store.exportJson();
    for (final bad in ['probably', '2']) {
      final csv =
          'name,side,likely_to_come\r\nMaya,bride,no\r\n"Jo\r\nLee",groom,yes\r\nOmar,groom,$bad';
      expect(
        () => store.importGuests(decodeGuestCsv(csv)),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message.toLowerCase(),
            'message',
            contains('line 5'),
          ),
        ),
      );
      expect(store.exportJson(), before);
    }
  });
}
