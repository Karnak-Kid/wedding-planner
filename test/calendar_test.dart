import 'package:cupertino_ui/cupertino_ui.dart' as ios;
import 'package:everafter/design.dart';
import 'package:everafter/features/calendar_math.dart';
import 'package:everafter/features/calendar_page.dart';
import 'package:everafter/planner.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

PlannerEvent event(
  String title,
  DateTime start,
  DateTime end, {
  bool allDay = false,
}) => PlannerEvent(
  id: title,
  title: title,
  start: start,
  end: end,
  allDay: allDay,
  description: '',
);

void main() {
  test('daily repeats jump to the viewed month, week and day and include their last date', () {
    final series = event(
      'Call',
      DateTime(2027, 4, 5, 9, 30),
      DateTime(2027, 4, 5, 10),
    ).copyWith(repeat: EventRepeat.daily, repeatUntil: DateTime(2140, 5, 7));
    expect(
      occurrences(series, DateTime(2140, 4), DateTime(2140, 5)),
      hasLength(30),
    );
    expect(
      occurrences(series, DateTime(2140, 5, 3), DateTime(2140, 5, 10)),
      hasLength(5),
    );
    expect(
      calendarSlots([series], DateTime(2140, 5, 7)).single.startMinute,
      570,
    );
    expect(eventOnDay(series, DateTime(2140, 5, 8)), isFalse);
    expect(eventOnDay(series, DateTime(2027, 4, 4)), isFalse);
  });
  test(
    'weekly overnight series covers both days and search finds the next start',
    () {
      final series = event(
        'Dinner',
        DateTime(2027, 4, 5, 22),
        DateTime(2027, 4, 6, 1),
      ).copyWith(repeat: EventRepeat.weekly);
      expect(
        calendarSearchDate(series, DateTime(2027, 4, 7)),
        DateTime(2027, 4, 12),
      );
      expect(
        calendarSearchDate(series, DateTime(2027, 4, 13)),
        DateTime(2027, 4, 13),
      );
      expect(
        calendarSlots([series], DateTime(2027, 4, 13)).single.endMinute,
        60,
      );
      expect(eventOnDay(series, DateTime(2027, 4, 14)), isFalse);
      expect(
        occurrences(series, DateTime(2027, 4, 1), DateTime(2027, 4, 8)),
        hasLength(1),
      );
    },
  );
  test(
    'monthly repeats skip short months, preserve all-day length and round-trip',
    () {
      final original = event(
        'Visit',
        DateTime(2027, 1, 31),
        DateTime(2027, 2, 2),
        allDay: true,
      );
      final oldBackup = original.toJson();
      expect(PlannerEvent.fromJson(oldBackup).repeat, EventRepeat.none);
      final series = original.copyWith(
        repeat: EventRepeat.monthly,
        repeatUntil: DateTime(2027, 3, 31),
      );
      final decoded = PlannerEvent.fromJson(series.toJson());
      expect(decoded.repeatUntil, DateTime(2027, 3, 31));
      expect(decoded.repeat, EventRepeat.monthly);
      final list = occurrences(
        decoded,
        DateTime(2027, 1),
        DateTime(2028, 1),
      ).toList();
      expect(list.map((e) => e.start), [
        DateTime(2027, 1, 31),
        DateTime(2027, 3, 31),
      ]);
      expect(list.last.end, DateTime(2027, 4, 2));
      expect(eventOnDay(decoded, DateTime(2027, 4, 1)), isTrue);
      expect(eventOnDay(decoded, DateTime(2027, 4, 2)), isFalse);
      expect(
        calendarSearchDate(decoded, DateTime(2027, 2, 2)),
        DateTime(2027, 3, 31),
      );
    },
  );
  test('month navigation clamps civil dates and weeks begin on Monday', () {
    expect(moveMonths(DateTime(2028, 1, 31), 1), DateTime(2028, 2, 29));
    expect(moveMonths(DateTime(2027, 1, 31), 1), DateTime(2027, 2, 28));
    expect(mondayOf(DateTime(2027, 1, 3)), DateTime(2026, 12, 28));
  });
  test('events span civil days but exclude an end exactly at midnight', () {
    final trip = event(
      'Trip',
      DateTime(2027, 1, 1),
      DateTime(2027, 1, 3),
      allDay: true,
    );
    expect(eventOnDay(trip, DateTime(2026, 12, 31)), isFalse);
    expect(eventOnDay(trip, DateTime(2027, 1, 1)), isTrue);
    expect(eventOnDay(trip, DateTime(2027, 1, 2)), isTrue);
    expect(eventOnDay(trip, DateTime(2027, 1, 3)), isFalse);
    final late = event(
      'Dinner',
      DateTime(2027, 1, 1, 23),
      DateTime(2027, 1, 2, 1),
    );
    expect(
      calendarSlots([trip, late], DateTime(2027, 1, 1)).single.endMinute,
      1440,
    );
    expect(
      calendarSlots([trip, late], DateTime(2027, 1, 2)).single.startMinute,
      0,
    );
  });
  test('overlap groups reuse free lanes and expand after a group ends', () {
    DateTime at(int m) => DateTime(2027, 1, 1, 0, m);
    final slots = calendarSlots([
      event('a', at(0), at(90)),
      event('b', at(30), at(60)),
      event('c', at(60), at(120)),
      event('d', at(120), at(130)),
    ], at(0));
    expect(slots.map((s) => s.lanes), [2, 2, 2, 1]);
    expect(slots.map((s) => s.lane), [0, 1, 1, 0]);
  });

  testWidgets('mobile calendar creates an event and completes a linked task', (
    tester,
  ) async {
    tester.view.useSize(const Size(390, 844));
    final date = calendarDay(DateTime.now());
    final store = PlannerStore();
    store.saveTask(
      PlannerTask(
        id: 'task',
        title: 'Confirm the florist',
        due: date,
        done: false,
        notes: '',
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: CalendarPage(store: store)),
      ),
    );
    await tester.tap(find.text('Add event').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText).first, 'Venue tour');
    await tester.ensureVisible(find.text('Save event'));
    await tester.tap(find.text('Save event'));
    await tester.pumpAndSettle();
    expect(store.events.single.title, 'Venue tour');
    await tester.ensureVisible(find.byType(Checkbox));
    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();
    expect(store.tasks.single.done, isTrue);
    expect(tester.takeException(), isNull);
  });

  const phones = TargetPlatformVariant({
    TargetPlatform.iOS,
    TargetPlatform.android,
  });

  testWidgets(
    'phone week shows upcoming entries, pages by swipe and returns to today',
    (tester) async {
      tester.view.useSize(const Size(360, 740));
      final today = calendarDay(DateTime.now());
      final next = moveDays(today, 2);
      final store = PlannerStore()
        ..saveEvent(event('Venue tour', next, moveDays(next, 2), allDay: true));
      await tester.pumpWidget(
        MaterialApp(
          theme: plannerTheme(),
          home: Scaffold(body: CalendarPage(store: store)),
        ),
      );
      expect(find.byTooltip('Next week'), findsOneWidget);
      expect(find.text('Venue tour').hitTestable(), findsOneWidget);
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(
        tester,
        meetsGuideline(
          defaultTargetPlatform == TargetPlatform.iOS
              ? iOSTapTargetGuideline
              : androidTapTargetGuideline,
        ),
      );
      await tester.drag(find.byKey(ValueKey(today)), const Offset(-140, 0));
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey(moveDays(today, 7))), findsOneWidget);
      expect(find.text('Venue tour'), findsNothing);
      await tester.tap(find.text('Today'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Month'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Next month'), findsOneWidget);
      await tester.drag(find.byKey(ValueKey(today)), const Offset(-140, 0));
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey(moveMonths(today, 1))), findsOneWidget);
      await tester.tap(find.text('Today'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Jump to date'));
      await tester.pumpAndSettle();
      expect(
        find.byType(
          defaultTargetPlatform == TargetPlatform.iOS
              ? ios.CupertinoDatePicker
              : DatePickerDialog,
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
    variant: phones,
  );

  testWidgets('phone search and event editor work with a landscape keyboard', (
    tester,
  ) async {
    tester.view.useSize(const Size(844, 390));
    addTearDown(tester.view.resetViewInsets);
    final day = DateTime(2030, 4, 7, 9);
    final store = PlannerStore()
      ..saveEvent(event('Florist', day, day.add(const Duration(hours: 1))));
    await tester.pumpWidget(
      MaterialApp(
        theme: plannerTheme(),
        home: Scaffold(body: CalendarPage(store: store)),
      ),
    );
    await tester.tap(find.byTooltip('Search calendar'));
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 232);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText), 'flori');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Florist'));
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(find.byTooltip('Next day'), findsOneWidget);
    await tester.tap(find.text('Florist'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byTooltip('Start time'));
    await tester.tap(find.byTooltip('Start time'));
    await tester.pumpAndSettle();
    expect(
      find.byType(
        defaultTargetPlatform == TargetPlatform.iOS
            ? ios.CupertinoDatePicker
            : TimePickerDialog,
      ),
      findsOneWidget,
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText).first, 'Bouquet fitting');
    tester.view.viewInsets = const FakeViewPadding(bottom: 232);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save event'));
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(store.events.single.title, 'Bouquet fitting');
    expect(store.events.single.start, day);
    await tester.tap(find.text('Bouquet fitting'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Delete event'));
    await tester.tap(find.text('Delete event'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keep event'));
    await tester.pumpAndSettle();
    expect(store.events.single.title, 'Bouquet fitting');
    await tester.tap(find.text('Delete event'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete event').last);
    await tester.pumpAndSettle();
    expect(store.events, isEmpty);
    expect(tester.takeException(), isNull);
  }, variant: phones);

  testWidgets(
    'small phones keep calendar and event fields usable at large text sizes',
    (tester) async {
      tester.view.useSize(const Size(320, 568));
      tester.platformDispatcher.textScaleFactorTestValue = 1.7;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final store = PlannerStore.sample();
      await tester.pumpWidget(
        MaterialApp(
          theme: plannerTheme(),
          home: Scaffold(body: CalendarPage(store: store)),
        ),
      );
      await tester.tap(find.text('Month'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add event'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save event'));
      await tester.pumpAndSettle();
      expect(find.text('Give this event a title.'), findsOneWidget);
      await tester.enterText(find.byType(EditableText).first, 'Rehearsal');
      await tester.ensureVisible(find.text('All day'));
      await tester.tap(find.text('All day'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Start time'), findsNothing);
      await tester.ensureVisible(find.text('Does not repeat'));
      await tester.tap(find.text('Does not repeat'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Weekly').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save series'));
      await tester.pumpAndSettle();
      final saved = store.events.singleWhere((e) => e.title == 'Rehearsal');
      expect(saved.allDay, isTrue);
      expect(saved.repeat, EventRepeat.weekly);
      expect(tester.takeException(), isNull);
    },
    variant: phones,
  );

  testWidgets('desktop month supports moving an event to a new day and undo', (
    tester,
  ) async {
    tester.view.useSize(const Size(1200, 1000));
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, 10, 9);
    final next = DateTime(now.year, now.month, 11);
    final store = PlannerStore();
    store.saveEvent(
      event('Visit the venue', start, start.add(const Duration(minutes: 45))),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: CalendarPage(store: store)),
      ),
    );
    final source = find.text('Visit the venue').first;
    final target = find.byKey(ValueKey(next));
    await tester.ensureVisible(source);
    final drag = await tester.startGesture(tester.getCenter(source));
    await drag.moveTo(tester.getCenter(target));
    await tester.pump();
    await drag.up();
    await tester.pumpAndSettle();
    expect(store.events.single.start, DateTime(now.year, now.month, 11, 9));
    expect(store.events.single.end, DateTime(now.year, now.month, 11, 9, 45));
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(store.events.single.start, start);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'a later occurrence opens the series master and deleting removes every repeat',
    (tester) async {
      tester.view.useSize(const Size(1100, 950));
      final store = PlannerStore();
      final now = DateTime.now();
      final day = calendarDay(now);
      final first = DateTime(now.year, now.month, now.day - 21, 10);
      store.saveEvent(
        event(
          'Weekly check-in',
          first,
          first.add(const Duration(hours: 1)),
        ).copyWith(repeat: EventRepeat.weekly),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: CalendarPage(store: store)),
        ),
      );
      final item = find.widgetWithText(ListTile, 'Weekly check-in');
      await tester.ensureVisible(item);
      await tester.tap(item);
      await tester.pumpAndSettle();
      expect(find.text('Edit series'), findsOneWidget);
      await tester.enterText(find.byType(EditableText).first, 'Weekly calls');
      await tester.tap(find.text('Save series'));
      await tester.pumpAndSettle();
      expect(store.events.single.start, first);
      expect(eventOnDay(store.events.single, day), isTrue);
      final renamed = find.widgetWithText(ListTile, 'Weekly calls');
      await tester.ensureVisible(renamed);
      await tester.tap(renamed);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Delete series'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete series'));
      await tester.pumpAndSettle();
      expect(store.events, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'week view opens, and calendar search finds a future event for editing',
    (tester) async {
      tester.view.useSize(const Size(1200, 930));
      final store = PlannerStore();
      final start = DateTime(2030, 3, 10, 13);
      store.saveEvent(
        event(
          'Flowers consultation',
          start,
          start.add(const Duration(hours: 1)),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: CalendarPage(store: store)),
        ),
      );
      await tester.tap(find.text('Week'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Next week'), findsOneWidget);
      await tester.tap(find.byTooltip('Search calendar'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText), 'flowers');
      await tester.tap(find.widgetWithText(ListTile, 'Flowers consultation'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Next day'), findsOneWidget);
      final tile = find.widgetWithText(ListTile, 'Flowers consultation');
      await tester.ensureVisible(tile);
      await tester.tap(tile);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Delete event'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete event'));
      await tester.pumpAndSettle();
      expect(store.events, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
}

extension on TestFlutterView {
  void useSize(Size size) {
    devicePixelRatio = 1.0;
    physicalSize = size;
    addTearDown(() {
      resetDevicePixelRatio();
      resetPhysicalSize();
    });
  }
}
