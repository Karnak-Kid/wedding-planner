import '../planner.dart';

DateTime calendarDay(DateTime value) =>
    DateTime(value.year, value.month, value.day);

DateTime moveDays(DateTime value, int count) =>
    DateTime(value.year, value.month, value.day + count);

DateTime mondayOf(DateTime value) => moveDays(value, 1 - value.weekday);

int civilDayDistance(DateTime from, DateTime to) => DateTime.utc(
  to.year,
  to.month,
  to.day,
).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

/// Retains the displayed segment's offset when moving a multi-day event.
PlannerEvent shiftEvent(PlannerEvent event, DateTime from, DateTime to) {
  final days = civilDayDistance(from, to);
  final old = event.start;
  final start = DateTime(
    old.year,
    old.month,
    old.day + days,
    old.hour,
    old.minute,
    old.second,
    old.millisecond,
    old.microsecond,
  );
  final end = event.allDay
      ? moveDays(event.end, days)
      : start.add(event.end.difference(old));
  return event.copyWith(start: start, end: end);
}

DateTime moveMonths(DateTime value, int count) {
  final first = DateTime(value.year, value.month + count);
  final last = DateTime(first.year, first.month + 1, 0).day;
  return DateTime(first.year, first.month, value.day > last ? last : value.day);
}

/// Jumps directly to the first eligible start on or after the requested date.
/// Monthly series follow the original day and skip months without that day.
DateTime? _nextStartDay(PlannerEvent event, DateTime at) {
  final first = calendarDay(event.start);
  final after = calendarDay(at);
  var candidate = first;
  if (after.isAfter(first)) {
    switch (event.repeat) {
      case EventRepeat.none:
        return null;
      case EventRepeat.daily:
        candidate = after;
      case EventRepeat.weekly:
        candidate = moveDays(
          first,
          (civilDayDistance(first, after) + 6) ~/ 7 * 7,
        );
      case EventRepeat.monthly:
        var month = DateTime(after.year, after.month);
        while (true) {
          candidate = DateTime(month.year, month.month, first.day);
          if (candidate.month == month.month && !candidate.isBefore(after)) {
            break;
          }
          month = DateTime(month.year, month.month + 1);
        }
    }
  }
  final until = event.repeatUntil;
  return until != null && candidate.isAfter(calendarDay(until))
      ? null
      : candidate;
}

/// Only materializes occurrences overlapping the requested civil-day range.
/// Timed meetings retain elapsed duration. All-day meetings retain day count.
Iterable<PlannerEvent> occurrences(
  PlannerEvent event,
  DateTime from,
  DateTime untilExclusive,
) sync* {
  final fromDay = calendarDay(from);
  final endDay = calendarDay(untilExclusive);
  if (!endDay.isAfter(fromDay) || !event.start.isBefore(endDay)) return;
  if (event.repeat == EventRepeat.none) {
    if (event.end.isAfter(fromDay)) yield event;
    return;
  }
  final earliest = event.allDay
      ? moveDays(fromDay, -civilDayDistance(event.start, event.end))
      : calendarDay(fromDay.subtract(event.end.difference(event.start)));
  var day = _nextStartDay(event, earliest);
  while (day != null && day.isBefore(endDay)) {
    final occurrence = shiftEvent(event, event.start, day);
    if (occurrence.start.isBefore(endDay) && occurrence.end.isAfter(fromDay)) {
      yield occurrence;
    }
    day = _nextStartDay(event, moveDays(day, 1));
  }
}

/// End times are exclusive, including the midnight after an all-day event.
bool eventOnDay(PlannerEvent event, DateTime day) =>
    occurrences(event, day, moveDays(day, 1)).isNotEmpty;

/// Search returns the viewed date when covered, otherwise the next occurrence.
/// An ended series stays discoverable through its first recorded occurrence.
DateTime calendarSearchDate(PlannerEvent event, DateTime reference) {
  if (eventOnDay(event, reference)) return calendarDay(reference);
  return _nextStartDay(event, reference) ?? calendarDay(event.start);
}

class CalendarSlot {
  CalendarSlot(this.event, this.startMinute, this.endMinute);
  final PlannerEvent event;
  final int startMinute;
  final int endMinute;
  int lane = 0;
  int lanes = 1;
}

/// Events which overlap share the column width for their overlap group.
List<CalendarSlot> calendarSlots(Iterable<PlannerEvent> events, DateTime date) {
  final day = calendarDay(date);
  final next = moveDays(day, 1);
  final slots =
      <CalendarSlot>[
        for (final series in events)
          if (!series.allDay)
            for (final event in occurrences(series, day, next))
              CalendarSlot(
                event,
                event.start.isBefore(day)
                    ? 0
                    : event.start.hour * 60 + event.start.minute,
                !event.end.isBefore(next)
                    ? 1440
                    : event.end.hour * 60 + event.end.minute,
              ),
      ]..sort((a, b) {
        final start = a.startMinute.compareTo(b.startMinute);
        return start != 0 ? start : b.endMinute.compareTo(a.endMinute);
      });
  final group = <CalendarSlot>[];
  final laneEnds = <int>[];
  var groupEnd = 0;
  void finishGroup() {
    for (final entry in group) {
      entry.lanes = laneEnds.length;
    }
    group.clear();
    laneEnds.clear();
  }

  for (final slot in slots) {
    if (group.isNotEmpty && slot.startMinute >= groupEnd) finishGroup();
    final lane = laneEnds.indexWhere((end) => end <= slot.startMinute);
    slot.lane = lane < 0 ? laneEnds.length : lane;
    if (lane < 0) {
      laneEnds.add(slot.endMinute);
    } else {
      laneEnds[lane] = slot.endMinute;
    }
    if (group.isEmpty || slot.endMinute > groupEnd) groupEnd = slot.endMinute;
    group.add(slot);
  }
  finishGroup();
  return slots;
}
