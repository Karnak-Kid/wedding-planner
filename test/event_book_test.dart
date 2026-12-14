import 'dart:convert';

import 'package:everafter/events/event_book.dart';
import 'package:everafter/main.dart';
import 'package:everafter/mobile.dart';
import 'package:everafter/planner.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _Library {
  _Library([this.raw]);

  String? raw;
  bool full = false;
  int writes = 0;

  Future<EventBook> open() async {
    final book = await EventBook.open(
      raw: raw,
      write: (snapshot) async {
        writes++;
        if (full) throw StateError('Disk full');
        raw = snapshot;
      },
    );
    addTearDown(book.dispose);
    return book;
  }
}

Future<void> _tap(WidgetTester tester, Finder control) async {
  await tester.pumpAndSettle();
  await tester.ensureVisible(control.last);
  await tester.pumpAndSettle();
  await tester.tap(control.last);
  await tester.pumpAndSettle();
}

void main() {
  test('forgetting a provisioned host survives later private edits', () async {
    final key = 'k' * 43;
    final setup =
        'EA1.${base64Url.encode(utf8.encode(jsonEncode({'url': 'https://example.com', 'createKey': key})))}';
    String raw = PlannerStore().exportJson();
    Future<EventBook> open() => EventBook.open(
      raw: raw,
      write: (value) async => raw = value,
      ownerSetup: setup,
    );
    final book = await open();
    addTearDown(book.dispose);
    expect(book.hasHost, isTrue);
    expect(book.active.store.exportJson(), isNot(contains(key)));
    await book.forgetHost();
    book.active.store.setBudget(42, 'USD');
    await book.active.store.saved;
    expect(raw, isNot(contains(key)));
    final restarted = await open();
    addTearDown(restarted.dispose);
    expect(restarted.hasHost, isFalse);
    expect(restarted.active.store.budget, 42);
  });

  test('v1 plans migrate intact and exports contain only one event', () async {
    final original = PlannerStore.sample(today: DateTime(2027))
      ..setWedding('Spring ceremony', DateTime(2027, 4, 10))
      ..saveGuest(
        const WeddingGuest(
          id: 'guest',
          name: 'Lydia',
          side: GuestSide.bride,
          additionalGuests: 2,
        ),
      );
    final legacy = original.exportJson();
    final disk = _Library(legacy);
    final book = await disk.open();
    final first = book.active;
    expect(disk.writes, 0);
    expect(book.events.single, same(first));
    expect(first.store.exportJson(), legacy);
    expect(first.status, EventSync.local);

    final date = DateTime(2027, 7, 15);
    await book.create(name: '  Summer party  ', date: date, budget: 1500.50);
    final second = book.active;
    expect(second.id, isNot(first.id));
    expect(second.shared, isFalse);
    expect(second.store.weddingName, 'Summer party');
    expect(second.store.budget, 1500.50);
    expect(second.store.weddingDate, date);
    expect(second.store.events.single.start, date);
    expect(second.store.options, isEmpty);
    expect(second.store.tasks, isEmpty);
    expect(second.store.notes, isEmpty);
    expect(second.store.guests, isEmpty);

    // The same record ID can occur in two plans imported separately.
    second.store.saveGuest(
      const WeddingGuest(id: 'guest', name: 'Jordan', side: GuestSide.groom),
    );
    await second.store.saved;
    final backup = second.store.exportJson();
    expect(jsonDecode(backup)['version'], 1);
    expect(backup, isNot(contains('Lydia')));
    expect(jsonDecode(disk.raw!)['eventLibrary'], 1);

    final reopened = await disk.open();
    expect(reopened.events, hasLength(2));
    expect(reopened.active.id, second.id);
    expect(reopened.active.store.exportJson(), backup);
    await reopened.select(first.id);
    final restarted = await disk.open();
    expect(restarted.active.id, first.id);
    expect(restarted.active.store.exportJson(), legacy);
  });

  test('late edits save only to their originating event', () async {
    final disk = _Library();
    final book = await disk.open();
    final first = book.active;
    await book.create(name: 'Dinner', budget: 500);
    final second = book.active;
    first.store.setWedding('Ceremony', null);
    second.store.setWedding('Farewell dinner', null);
    await Future.wait([first.store.saved, second.store.saved]);

    final restored = await disk.open();
    expect(restored.active.id, second.id);
    expect(restored.active.store.weddingName, 'Farewell dinner');
    await restored.select(first.id);
    expect(restored.active.store.weddingName, 'Ceremony');
  });

  test(
    'failed library writes leave the list and selection unchanged',
    () async {
      final disk = _Library();
      final book = await disk.open();
      final first = book.active;
      await book.create(name: 'Dinner', budget: 500);
      final second = book.active;
      final snapshot = disk.raw;
      disk.full = true;
      for (final action in [
        () => book.select(first.id),
        () => book.create(name: 'Brunch', budget: 0),
        () => book.removeLocal(first.id),
        () => book.removeLocal(second.id),
      ]) {
        await expectLater(action(), throwsA(isA<EventFailure>()));
        expect(book.active, same(second));
        expect(book.events, [first, second]);
        expect(disk.raw, snapshot);
      }

      second.store.setWedding('Family dinner', null);
      await second.store.saved;
      expect(second.store.storageError, isNotNull);
      disk.full = false;
      await expectLater(book.select(first.id), throwsA(isA<EventFailure>()));
      expect(disk.raw, snapshot);
      second.store.retrySave();
      await book.select(first.id);
      expect(second.store.storageError, isNull);
      final reopened = await disk.open();
      expect(reopened.active.id, first.id);
      await reopened.select(second.id);
      expect(reopened.active.store.weddingName, 'Family dinner');
    },
  );

  test('removing the last event persists a new blank private plan', () async {
    final disk = _Library();
    final book = await disk.open();
    final removed = book.active;
    await book.removeLocal(removed.id);
    final blank = book.events.single;
    expect(book.active, same(blank));
    expect(blank.id, isNot(removed.id));
    expect(blank.shared, isFalse);
    expect(blank.store.budget, 0);
    expect(blank.store.options, isEmpty);
    expect(blank.store.notes, isEmpty);

    // An old editor must not resurrect an event after deletion.
    removed.store.setWedding('Old plan', null);
    await removed.store.saved;
    expect(removed.store.storageError, isNotNull);
    final reopened = await disk.open();
    expect(reopened.events.single.id, blank.id);
    expect(reopened.active.store.exportJson(), blank.store.exportJson());
  });

  test('damaged libraries never get overwritten with a sample', () async {
    final row = {'id': 'a', 'plan': jsonDecode(PlannerStore().exportJson())};
    final valid = {
      'eventLibrary': 1,
      'active': 'a',
      'events': [row],
    };
    for (final data in [
      {...valid, 'eventLibrary': 2},
      {...valid, 'active': 'missing'},
      {
        ...valid,
        'events': [row, row],
      },
      {
        ...valid,
        'events': [
          row,
          {...row, 'id': ''},
        ],
      },
      {
        ...valid,
        'events': [
          row,
          {
            'id': 'b',
            'plan': {'version': 2},
          },
        ],
      },
    ]) {
      final disk = _Library(jsonEncode(data));
      await expectLater(
        disk.open(),
        throwsA(anyOf(isA<FormatException>(), isA<StateError>())),
      );
      expect(disk.writes, 0);
    }
  });

  testWidgets(
    'creating and switching events in the app keeps notes separate',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = switch (defaultTargetPlatform) {
        TargetPlatform.android => const Size(360, 740),
        TargetPlatform.iOS => const Size(393, 852),
        _ => const Size(1280, 900),
      };
      addTearDown(tester.view.reset);
      final original = PlannerStore.sample()
        ..setWedding('Spring ceremony', null);
      final book = await _Library(original.exportJson()).open();
      final first = book.active;
      await tester.pumpWidget(EverafterApp(book: book, store: first.store));
      final picker = find.byTooltip('My events');
      final notes = find.text('Notes').hitTestable().first;
      await _tap(tester, picker);
      await _tap(tester, find.text('New event'));
      await tester.enterText(
        find.byKey(const ValueKey('event-name')),
        'Brunch',
      );
      await tester.enterText(find.byKey(const ValueKey('event-budget')), '840');
      await _tap(tester, find.text('Create event'));
      final second = book.active;
      expect(second.store.budget, 840);
      expect(find.text('Brunch').hitTestable(), findsWidgets);
      expect(find.text('Join event'), findsNothing);
      await _tap(tester, notes);
      expect(find.text('A place for your first idea'), findsOneWidget);
      await _tap(tester, find.text('New note'));
      final fields = find.descendant(
        of: find.byType(PlannerEditor),
        matching: find.byType(EditableText),
      );
      await tester.enterText(fields.first, 'Coffee order');
      await _tap(tester, find.text('Save note'));
      expect(second.store.notes.single.title, 'Coffee order');

      await _tap(tester, picker);
      await _tap(tester, find.text('Spring ceremony'));
      expect(book.active, same(first));
      await _tap(tester, notes);
      expect(find.text('Questions for the venue tour'), findsOneWidget);
      expect(find.text('Coffee order'), findsNothing);

      await _tap(tester, picker);
      await _tap(tester, find.text('Brunch'));
      expect(book.active, same(second));
      await _tap(tester, notes);
      expect(find.text('Coffee order'), findsOneWidget);
      expect(find.text('Questions for the venue tour'), findsNothing);
      expect(tester.takeException(), isNull);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.macOS,
      TargetPlatform.iOS,
      TargetPlatform.android,
    }),
  );
}
