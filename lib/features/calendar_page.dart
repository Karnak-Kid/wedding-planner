import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart' as ios;
import 'package:material_ui/material_ui.dart';

import '../design.dart';
import '../mobile.dart';
import '../planner.dart';
import 'calendar_math.dart';
import 'organizer_pages.dart' show showTaskEditor;

enum _View { month, week, day }

typedef _Dragged = ({Identified item, DateTime day});

const _months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];
const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _softRose = Color(0xfff6e7e7);
const _softSage = Color(0xffe7eee7);
const _sageText = Color(0xff405d49);
const _roseText = Color(0xff733d50);

String _month(DateTime d) => _months[d.month - 1];
String _shortDate(DateTime d) => '${_month(d).substring(0, 3)} ${d.day}';
int _monthRows(DateTime first) {
  final days = DateUtils.getDaysInMonth(first.year, first.month);
  return ((first.weekday - 1 + days) / 7).ceil();
}

String _clock(BuildContext context, DateTime time) =>
    MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.fromDateTime(time),
      alwaysUse24HourFormat: MediaQuery.of(context).alwaysUse24HourFormat,
    );
String _eventTime(BuildContext context, PlannerEvent event) {
  if (event.allDay) {
    final last = moveDays(event.end, -1);
    if (DateUtils.isSameDay(event.start, last)) return 'All day';
    return 'All day · ${_shortDate(event.start)} – ${_shortDate(last)}';
  }
  if (DateUtils.isSameDay(event.start, event.end)) {
    return '${_clock(context, event.start)} – ${_clock(context, event.end)}';
  }
  return '${_shortDate(event.start)}, ${_clock(context, event.start)} – ${_shortDate(event.end)}, ${_clock(context, event.end)}';
}

class CalendarPage extends StatefulWidget {
  const CalendarPage({super.key, required this.store});
  final PlannerStore store;
  @override
  State<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends State<CalendarPage> {
  var _date = calendarDay(DateTime.now());
  late _View _view = usePhoneLayout(context) ? _View.week : _View.month;
  double _swipeDistance = 0;
  final _pageScroll = ScrollController();
  final _agendaKey = GlobalKey();

  @override
  void dispose() {
    _pageScroll.dispose();
    super.dispose();
  }

  void _select(DateTime day) => setState(() => _date = calendarDay(day));
  void _move(int step) {
    _select(switch (_view) {
      _View.month => moveMonths(_date, step),
      _View.week => moveDays(_date, step * 7),
      _View.day => moveDays(_date, step),
    });
  }

  Future<void> _jump() async {
    final chosen = await showPlannerDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(1),
      lastDate: DateTime(9999, 12, 31),
    );
    if (mounted && chosen != null) _select(chosen);
  }

  Future<void> _search() async {
    final chosen = await showPlannerEditor<DateTime>(
      context: context,
      barrierDismissible: true,
      builder: (_) => _CalendarSearch(store: widget.store, reference: _date),
    );
    if (mounted && chosen != null) {
      setState(() {
        _date = calendarDay(chosen);
        _view = _View.day;
      });
    }
  }

  Future<void> _editEvent({PlannerEvent? event, DateTime? at}) async {
    final master = event == null
        ? null
        : widget.store.events.where((s) => s.id == event.id).firstOrNull;
    final date = await showPlannerEditor<DateTime>(
      context: context,
      builder: (_) => _EventEditor(
        store: widget.store,
        event: master,
        at: at ?? DateTime(_date.year, _date.month, _date.day, 9),
      ),
    );
    if (mounted && date != null) {
      final updated = widget.store.events
          .where((s) => s.id == master?.id)
          .firstOrNull;
      _select(
        updated != null && event != null && updated.repeat != EventRepeat.none
            ? calendarSearchDate(updated, event.start)
            : date,
      );
    }
  }

  List<PlannerEvent> _eventsFor(DateTime day) =>
      widget.store.events
          .expand((e) => occurrences(e, day, moveDays(day, 1)))
          .toList()
        ..sort(
          (a, b) => a.allDay != b.allDay
              ? (a.allDay ? -1 : 1)
              : a.start.compareTo(b.start),
        );
  List<PlannerTask> _tasksFor(DateTime day) =>
      widget.store.tasks
          .where((t) => t.due != null && DateUtils.isSameDay(t.due, day))
          .toList()
        ..sort(
          (a, b) =>
              a.done == b.done ? a.title.compareTo(b.title) : (a.done ? 1 : -1),
        );

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.store,
    builder: (context, _) => LayoutBuilder(
      builder: (context, constraints) {
        if (usePhoneLayout(context)) return _phone(constraints);
        final narrow = constraints.maxWidth < 650;
        final inset = constraints.maxWidth < 420
            ? 14.0
            : narrow
            ? 20.0
            : 32.0;
        final add = FilledButton.icon(
          onPressed: () => _editEvent(),
          icon: const Icon(Icons.add, size: 18),
          label: const Text('Add event'),
        );
        return SingleChildScrollView(
          controller: _pageScroll,
          padding: EdgeInsets.fromLTRB(inset, narrow ? 20 : 32, inset, 40),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1300),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'PLANNING STUDIO',
                    style: TextStyle(
                      fontSize: 10,
                      letterSpacing: 2.2,
                      color: InkColors.muted,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Calendar',
                          style: titleStyle(narrow ? 36 : 44),
                        ),
                      ),
                      if (!narrow) add,
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Keep your appointments and to-dos together.',
                    style: TextStyle(color: InkColors.muted, fontSize: 15),
                  ),
                  if (narrow) ...[const SizedBox(height: 14), add],
                  const SizedBox(height: 24),
                  _Panel(
                    child: Column(
                      children: [
                        Padding(
                          padding: EdgeInsets.all(narrow ? 12 : 18),
                          child: _toolbar(narrow),
                        ),
                        Divider(height: 1, color: InkColors.line),
                        if (_view == _View.month) _monthGrid() else _timeView(),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  KeyedSubtree(key: _agendaKey, child: _agenda()),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );

  Widget _phone(BoxConstraints constraints) {
    // Let the seven touch targets use the side margins on smaller phones.
    const weekWidth = 7 * 48.0;
    final inset = ((constraints.maxWidth - weekWidth) / 2).clamp(0.0, 18.0);
    final inner = EdgeInsets.symmetric(horizontal: 18 - inset);
    final split =
        constraints.maxWidth >= 2 * weekWidth + 54 &&
        constraints.maxHeight < 500;
    final calendar = Column(
      children: [
        Padding(
          padding: inner,
          child: MobileSegments<_View>(
            items: const {
              _View.month: 'Month',
              _View.week: 'Week',
              _View.day: 'Day',
            },
            value: _view,
            onChanged: (view) => setState(() => _view = view),
          ),
        ),
        const SizedBox(height: 6),
        _phoneDates(inner),
      ],
    );
    final agenda = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _agenda(),
        if (_view == _View.week) ..._upcoming(),
        if (_view == _View.day) ...[
          const SizedBox(height: 16),
          _Panel(child: _hourlySchedule([_date])),
        ],
      ],
    );
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragStart: (_) => _swipeDistance = 0,
      onHorizontalDragUpdate: (update) => _swipeDistance += update.delta.dx,
      onHorizontalDragEnd: (end) {
        final speed = end.primaryVelocity ?? 0;
        if (_swipeDistance.abs() < 40 && speed.abs() < 300) return;
        _move((speed.abs() >= 300 ? speed : _swipeDistance) < 0 ? 1 : -1);
      },
      child: SingleChildScrollView(
        primary: true,
        padding: EdgeInsets.fromLTRB(inset, 12, inset, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: inner,
              child: MobilePageHeading(
                title: 'Calendar',
                action: 'Add event',
                onPressed: () => _editEvent(),
                secondary: IconButton(
                  tooltip: 'Search calendar',
                  onPressed: _search,
                  icon: Icon(
                    isAppleMobile(context)
                        ? ios.CupertinoIcons.search
                        : Icons.search_rounded,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),
            if (split)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: calendar),
                  const SizedBox(width: 18),
                  Expanded(child: agenda),
                ],
              )
            else ...[
              calendar,
              const SizedBox(height: 14),
              Padding(padding: inner, child: agenda),
            ],
          ],
        ),
      ),
    );
  }

  Widget _arrows() => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton(
        tooltip: 'Previous ${_view.name}',
        onPressed: () => _move(-1),
        icon: const Icon(Icons.chevron_left, size: 22),
      ),
      IconButton(
        tooltip: 'Next ${_view.name}',
        onPressed: () => _move(1),
        icon: const Icon(Icons.chevron_right, size: 22),
      ),
    ],
  );

  Widget _phoneDates(EdgeInsets inset) => LayoutBuilder(
    builder: (context, size) {
      final scaledWidth =
          (size.maxWidth - inset.horizontal) *
          16 /
          MediaQuery.textScalerOf(context).scale(16);
      final label = _view == _View.day
          ? '${_shortDate(_date)}, ${_date.year}'
          : '${scaledWidth < 340 ? _month(_date).substring(0, 3) : _month(_date)} ${_date.year}';
      final month = _view == _View.month;
      final first = month ? DateTime(_date.year, _date.month) : _date;
      final start = mondayOf(first);
      final rows = month ? _monthRows(first) : 1;
      final jump = Tooltip(
        message: 'Jump to date',
        child: TextButton(
          onPressed: _jump,
          style: TextButton.styleFrom(
            padding: EdgeInsets.zero,
            alignment: Alignment.centerLeft,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(child: Text(label, style: titleStyle(19))),
              const Icon(Icons.expand_more_rounded, size: 20),
            ],
          ),
        ),
      );
      final actions = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextButton(
            onPressed: () => _select(DateTime.now()),
            child: const Text('Today'),
          ),
          _arrows(),
        ],
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: inset,
            child: scaledWidth < 270
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [jump, actions],
                  )
                : Row(
                    children: [
                      Expanded(child: jump),
                      actions,
                    ],
                  ),
          ),
          if (_view != _View.day) ...[
            const SizedBox(height: 4),
            ExcludeSemantics(
              child: Row(
                children: [
                  for (final name in _days)
                    Expanded(
                      child: Text(
                        scaledWidth < 300 ? name[0] : name,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: InkColors.muted,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            for (var row = 0; row < rows; row++)
              Row(
                children: [
                  for (var col = 0; col < 7; col++)
                    Expanded(child: _phoneDay(moveDays(start, row * 7 + col))),
                ],
              ),
          ],
        ],
      );
    },
  );

  Widget _phoneDay(DateTime day) {
    final selected = DateUtils.isSameDay(day, _date);
    final today = DateUtils.isSameDay(day, DateTime.now());
    final events = _eventsFor(day).length;
    final tasks = _tasksFor(day).length;
    final label = MaterialLocalizations.of(context).formatFullDate(day);
    return Semantics(
      key: ValueKey(day),
      selected: selected,
      button: true,
      label: [
        if (today) 'Today',
        label,
        if (events > 0) events == 1 ? '1 event' : '$events events',
        if (tasks > 0) tasks == 1 ? '1 to-do' : '$tasks to-dos',
      ].join(', '),
      excludeSemantics: true,
      onTap: () => _select(day),
      child: InkWell(
        onTap: () => _select(day),
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Column(
            children: [
              Container(
                height: 34,
                width: 34,
                alignment: Alignment.center,
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: selected ? InkColors.plum : null,
                  border: today ? Border.all(color: InkColors.plum) : null,
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '${day.day}',
                    style: TextStyle(
                      color: selected
                          ? Colors.white
                          : _view == _View.month && _date.month != day.month
                          ? InkColors.muted
                          : InkColors.ink,
                      fontSize: 15,
                      fontWeight: selected || today ? FontWeight.bold : null,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 2),
              SizedBox(
                height: 6,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (events > 0) const _Dot(InkColors.rose),
                    if (events > 0 && tasks > 0) const SizedBox(width: 3),
                    if (tasks > 0) const _Dot(InkColors.sage),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _toolbar(bool narrow) {
    final monday = mondayOf(_date);
    final sunday = moveDays(monday, 6);
    final label = switch (_view) {
      _View.month => '${_month(_date)} ${_date.year}',
      _View.day => '${_shortDate(_date)}, ${_date.year}',
      _View.week =>
        '${_shortDate(monday)} – ${monday.month == sunday.month ? sunday.day : _shortDate(sunday)}, ${sunday.year}',
    };
    final dateButton = TextButton(
      onPressed: _jump,
      style: TextButton.styleFrom(
        foregroundColor: InkColors.ink,
        padding: const EdgeInsets.symmetric(horizontal: 6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(child: Text(label, style: titleStyle(narrow ? 20 : 24))),
          const SizedBox(width: 3),
          const Icon(Icons.expand_more, size: 16),
        ],
      ),
    );
    final arrows = _arrows();
    final today = OutlinedButton(
      onPressed: () => _select(DateTime.now()),
      child: const Text('Today'),
    );
    final views = SegmentedButton<_View>(
      segments: const [
        ButtonSegment(value: _View.month, label: Text('Month')),
        ButtonSegment(value: _View.week, label: Text('Week')),
        ButtonSegment(value: _View.day, label: Text('Day')),
      ],
      showSelectedIcon: false,
      selected: {_view},
      onSelectionChanged: (value) => setState(() => _view = value.first),
      style: const ButtonStyle(
        visualDensity: VisualDensity.compact,
        padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 12)),
      ),
    );
    final search = IconButton(
      tooltip: 'Search calendar',
      onPressed: _search,
      icon: const Icon(Icons.search, size: 20),
    );
    return LayoutBuilder(
      builder: (context, size) {
        if (size.maxWidth >= 730) {
          return Row(
            children: [
              Flexible(child: dateButton),
              arrows,
              today,
              const Spacer(),
              search,
              views,
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Flexible(child: dateButton),
                arrows,
                search,
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 10,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [today, views],
            ),
          ],
        );
      },
    );
  }

  Widget _monthGrid() => LayoutBuilder(
    builder: (context, constraints) {
      final compact = constraints.maxWidth < 640;
      final first = DateTime(_date.year, _date.month);
      final start = mondayOf(first);
      final rows = _monthRows(first);
      return Column(
        children: [
          ColoredBox(
            color: InkColors.canvas,
            child: Row(
              children: [
                for (final label in _days)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      child: Text(
                        label.toUpperCase(),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: InkColors.muted,
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 1,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          for (var row = 0; row < rows; row++)
            Row(
              children: [
                for (var col = 0; col < 7; col++)
                  Expanded(
                    child: _dayCell(moveDays(start, row * 7 + col), compact),
                  ),
              ],
            ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 14),
            child: Wrap(
              spacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const _Legend(color: _roseText, text: 'Event'),
                const _Legend(color: _sageText, text: 'To-do'),
                if (!compact)
                  Text(
                    'Drag an entry to change its date.',
                    style: TextStyle(fontSize: 11, color: InkColors.muted),
                  ),
                TextButton.icon(
                  onPressed: () {
                    final target = _agendaKey.currentContext;
                    if (target != null) {
                      Scrollable.ensureVisible(
                        target,
                        duration: const Duration(milliseconds: 250),
                      );
                    }
                  },
                  icon: const Icon(Icons.south, size: 14),
                  label: Text('See ${_shortDate(_date)}'),
                ),
              ],
            ),
          ),
        ],
      );
    },
  );

  Widget _dayCell(DateTime day, bool compact) {
    final selected = DateUtils.isSameDay(day, _date);
    final today = DateUtils.isSameDay(day, DateTime.now());
    final events = _eventsFor(day);
    final tasks = _tasksFor(day);
    final total = events.length + tasks.length;
    final dateLabel = MaterialLocalizations.of(context).formatFullDate(day);
    final cell = Semantics(
      key: ValueKey(day),
      button: true,
      selected: selected,
      label: '$dateLabel, ${events.length} events, ${tasks.length} to-dos',
      child: Material(
        color: selected
            ? _softRose
            : day.month != _date.month
            ? InkColors.canvas
            : InkColors.surface,
        child: InkWell(
          onTap: () => _select(day),
          child: Container(
            height: compact ? 62 : 100,
            padding: EdgeInsets.fromLTRB(
              compact ? 2 : 5,
              5,
              compact ? 2 : 5,
              1,
            ),
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(color: InkColors.line),
                right: BorderSide(color: InkColors.line),
              ),
            ),
            child: Column(
              crossAxisAlignment: compact
                  ? CrossAxisAlignment.center
                  : CrossAxisAlignment.start,
              children: [
                Container(
                  alignment: Alignment.center,
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: today ? InkColors.plum : Colors.transparent,
                    border: selected && !today
                        ? Border.all(color: InkColors.plum)
                        : null,
                  ),
                  child: Text(
                    '${day.day}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: today || selected
                          ? FontWeight.bold
                          : FontWeight.normal,
                      color: today
                          ? Colors.white
                          : day.month == _date.month
                          ? InkColors.ink
                          : InkColors.muted,
                    ),
                  ),
                ),
                if (compact && total > 0) ...[
                  const SizedBox(height: 5),
                  Wrap(
                    spacing: 3,
                    children: [
                      if (events.isNotEmpty) const _Dot(_roseText),
                      if (tasks.isNotEmpty) const _Dot(_sageText),
                    ],
                  ),
                ],
                if (!compact) ...[
                  for (final event in events.take(2))
                    if (event.repeat != EventRepeat.none)
                      _ChipLine(
                        '↻ ${event.title}',
                        false,
                        () => _editEvent(event: event),
                      )
                    else
                      _moveable(
                        (item: event, day: day),
                        event.title,
                        _ChipLine(
                          event.title,
                          false,
                          () => _editEvent(event: event),
                        ),
                      ),
                  for (final task in tasks.take(math.max(0, 2 - events.length)))
                    _moveable(
                      (item: task, day: day),
                      task.title,
                      _ChipLine(
                        task.title,
                        true,
                        () => showTaskEditor(context, widget.store, task: task),
                        done: task.done,
                      ),
                    ),
                  if (total > 2)
                    Text(
                      '+${total - 2} more',
                      style: TextStyle(fontSize: 10, color: InkColors.muted),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    if (compact) return cell;
    return DragTarget<_Dragged>(
      onWillAcceptWithDetails: (details) =>
          !DateUtils.isSameDay(details.data.day, day),
      onAcceptWithDetails: (details) => _reschedule(details.data, day),
      builder: (_, accepted, _) => Stack(
        fit: StackFit.passthrough,
        children: [
          cell,
          if (accepted.isNotEmpty)
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.all(color: InkColors.rose, width: 2),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _moveable(_Dragged entry, String title, Widget child) =>
      Draggable<_Dragged>(
        data: entry,
        maxSimultaneousDrags: 1,
        dragAnchorStrategy: pointerDragAnchorStrategy,
        feedback: Material(
          color: InkColors.plum,
          borderRadius: BorderRadius.circular(6),
          child: Container(
            constraints: const BoxConstraints(maxWidth: 240),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 12),
            ),
          ),
        ),
        childWhenDragging: Opacity(opacity: .35, child: child),
        child: child,
      );

  void _reschedule(_Dragged drag, DateTime target) {
    final item = drag.item;
    final store = widget.store;
    late final String title;
    late final VoidCallback undo;
    if (item is PlannerTask) {
      title = item.title;
      final moved = item.copyWith(due: target);
      undo = () {
        if (store.tasks.contains(moved)) store.saveTask(item);
      };
      store.saveTask(moved);
    } else if (item is PlannerEvent) {
      title = item.title;
      final moved = shiftEvent(item, drag.day, target);
      undo = () {
        if (store.events.contains(moved)) store.saveEvent(item);
      };
      store.saveEvent(moved);
    } else {
      return;
    }
    _select(target);
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text('Moved “$title” to ${_shortDate(target)}.'),
        action: SnackBarAction(label: 'Undo', onPressed: undo),
      ),
    );
  }

  Widget _timeView() => LayoutBuilder(
    builder: (context, constraints) {
      final smallWeek = _view == _View.week && constraints.maxWidth < 680;
      final week = List.generate(7, (i) => moveDays(mondayOf(_date), i));
      final columns = _view == _View.week && !smallWeek ? week : [_date];
      return Column(
        children: [
          if (smallWeek)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  for (final day in week)
                    Expanded(
                      child: InkWell(
                        onTap: () => _select(day),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Column(
                            children: [
                              Text(
                                _days[day.weekday - 1],
                                style: TextStyle(
                                  fontSize: 10,
                                  color: InkColors.muted,
                                ),
                              ),
                              const SizedBox(height: 2),
                              CircleAvatar(
                                radius: 13,
                                backgroundColor: DateUtils.isSameDay(day, _date)
                                    ? InkColors.plum
                                    : Colors.transparent,
                                child: Text(
                                  '${day.day}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: DateUtils.isSameDay(day, _date)
                                        ? Colors.white
                                        : InkColors.ink,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          Row(
            children: [
              const SizedBox(width: 50),
              for (final day in columns)
                Expanded(
                  child: Tooltip(
                    message: 'Show schedule for ${_shortDate(day)}',
                    child: InkWell(
                      onTap: () => _select(day),
                      child: Container(
                        color: DateUtils.isSameDay(day, _date)
                            ? _softRose
                            : InkColors.canvas,
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        alignment: Alignment.center,
                        child: Text(
                          '${_days[day.weekday - 1]} ${day.day}',
                          style: TextStyle(
                            color: InkColors.ink,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 50,
                child: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'All day',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: InkColors.muted, fontSize: 10),
                  ),
                ),
              ),
              for (final day in columns)
                Expanded(
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 38),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 2,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      border: Border(left: BorderSide(color: InkColors.line)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final event in _eventsFor(
                          day,
                        ).where((e) => e.allDay))
                          _ChipLine(
                            event.title,
                            false,
                            () => _editEvent(event: event),
                          ),
                        for (final task in _tasksFor(day))
                          _ChipLine(
                            task.title,
                            true,
                            () => showTaskEditor(
                              context,
                              widget.store,
                              task: task,
                            ),
                            done: task.done,
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          Divider(height: 1, color: InkColors.line),
          _hourlySchedule(columns),
        ],
      );
    },
  );

  Widget _hourlySchedule(List<DateTime> columns) => _TimeGrid(
    key: ValueKey('${_view.name}-${columns.first}'),
    dates: columns,
    events: widget.store.events,
    onEvent: (event) => _editEvent(event: event),
    onCreate: (at) => _editEvent(at: at),
  );

  Iterable<Widget> _upcoming() sync* {
    var shown = 0;
    for (var i = 1; i <= 7 && shown < 3; i++) {
      final day = moveDays(_date, i);
      // Show a multi-day appointment only where it starts in this preview.
      final events = _eventsFor(day)
          .where((event) => DateUtils.isSameDay(day, event.start))
          .toList();
      final tasks = _tasksFor(day);
      if (events.isEmpty && tasks.isEmpty) continue;
      if (shown == 0) {
        yield const SizedBox(height: 22);
        yield Text('Coming up', style: titleStyle(21));
      }
      yield const SizedBox(height: 10);
      yield _agendaPanel(day, events, tasks, preview: true);
      shown++;
    }
  }

  Widget _agenda() => _agendaPanel(_date, _eventsFor(_date), _tasksFor(_date));

  Widget _agendaPanel(
    DateTime day,
    List<PlannerEvent> events,
    List<PlannerTask> tasks, {
    bool preview = false,
  }) {
    final phone = usePhoneLayout(context);
    final dates = MaterialLocalizations.of(context);
    final addTask = TextButton.icon(
      onPressed: () => showTaskEditor(context, widget.store, date: day),
      icon: const Icon(Icons.add_task, size: 18),
      label: const Text('Add to-do'),
    );
    return _Panel(
      child: Padding(
        padding: phone
            ? const EdgeInsets.fromLTRB(14, 10, 14, 12)
            : const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (phone) ...[
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      dates.formatMediumDate(day),
                      style: titleStyle(preview ? 18 : 21),
                    ),
                  ),
                  if (!preview) addTask,
                ],
              ),
              if (!preview) const Divider(height: 1, color: InkColors.line),
            ] else ...[
              Text(
                'DAILY AGENDA',
                style: TextStyle(
                  fontSize: 10,
                  letterSpacing: 1.8,
                  fontWeight: FontWeight.bold,
                  color: InkColors.muted,
                ),
              ),
              const SizedBox(height: 6),
              Text(dates.formatFullDate(day), style: titleStyle(23)),
              const SizedBox(height: 10),
            ],
            if (events.isEmpty && tasks.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Text(
                  'Nothing scheduled for this day.',
                  style: TextStyle(color: InkColors.muted),
                ),
              ),
            for (final event in events)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const CircleAvatar(
                  radius: 18,
                  backgroundColor: _softRose,
                  child: Icon(Icons.event_outlined, color: _roseText, size: 18),
                ),
                title: Text(event.title),
                subtitle: Text(
                  [
                    _eventTime(context, event),
                    if (event.repeat != EventRepeat.none)
                      'Repeats ${event.repeat.name}',
                    if (event.description.trim().isNotEmpty) event.description,
                  ].join('\n'),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: const Icon(Icons.chevron_right, size: 18),
                onTap: () => _editEvent(event: event),
              ),
            for (final task in tasks)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Checkbox(
                  value: task.done,
                  shape: phone && isAppleMobile(context)
                      ? const CircleBorder()
                      : null,
                  semanticLabel:
                      'Mark ${task.title} ${task.done ? "incomplete" : "complete"}',
                  onChanged: (checked) => widget.store.saveTask(
                    task.copyWith(done: checked ?? false),
                  ),
                ),
                title: Text(
                  task.title,
                  style: TextStyle(
                    decoration: task.done ? TextDecoration.lineThrough : null,
                  ),
                ),
                subtitle: Text(task.done ? 'Completed to-do' : 'To-do'),
                trailing: const Icon(Icons.chevron_right, size: 18),
                onTap: () => showTaskEditor(context, widget.store, task: task),
              ),
            if (!phone)
              Wrap(
                spacing: 6,
                children: [
                  TextButton.icon(
                    onPressed: () => _editEvent(),
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('Add event'),
                  ),
                  addTask,
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Material(
    clipBehavior: Clip.antiAlias,
    color: InkColors.surface,
    shape: RoundedRectangleBorder(
      side: BorderSide(color: InkColors.line),
      borderRadius: BorderRadius.circular(16),
    ),
    child: child,
  );
}

class _Dot extends StatelessWidget {
  const _Dot(this.color);
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
    width: 6,
    height: 6,
    decoration: BoxDecoration(shape: BoxShape.circle, color: color),
  );
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.text});
  final Color color;
  final String text;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      _Dot(color),
      const SizedBox(width: 5),
      Text(text, style: TextStyle(fontSize: 11, color: InkColors.muted)),
    ],
  );
}

class _ChipLine extends StatelessWidget {
  const _ChipLine(this.text, this.task, this.onTap, {this.done = false});
  final String text;
  final bool task;
  final bool done;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 2),
    child: Tooltip(
      message: text,
      child: Material(
        color: task ? _softSage : _softRose,
        borderRadius: BorderRadius.circular(4),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(4),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                height: 1.25,
                color: task ? _sageText : _roseText,
                decoration: done ? TextDecoration.lineThrough : null,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _TimeGrid extends StatefulWidget {
  const _TimeGrid({
    super.key,
    required this.dates,
    required this.events,
    required this.onEvent,
    required this.onCreate,
  });
  final List<DateTime> dates;
  final List<PlannerEvent> events;
  final ValueChanged<PlannerEvent> onEvent;
  final ValueChanged<DateTime> onCreate;
  @override
  State<_TimeGrid> createState() => _TimeGridState();
}

class _TimeGridState extends State<_TimeGrid> {
  static const double _hour = 56;
  late final ScrollController _scroll;
  @override
  void initState() {
    super.initState();
    final slots = widget.dates.expand(
      (day) => calendarSlots(widget.events, day),
    );
    final first = slots.fold<int>(
      24 * 60,
      (a, s) => math.min(a, s.startMinute),
    );
    _scroll = ScrollController(
      initialScrollOffset: first == 24 * 60
          ? 8 * _hour
          : math.max(0.0, (first ~/ 60 - 1) * _hour),
    );
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 450,
    child: Scrollbar(
      controller: _scroll,
      thumbVisibility: true,
      child: SingleChildScrollView(
        controller: _scroll,
        primary: false,
        child: SizedBox(
          height: 24 * _hour,
          child: Row(
            children: [
              SizedBox(
                width: 50,
                child: Column(
                  children: [
                    for (var i = 0; i < 24; i++)
                      Container(
                        height: _hour,
                        alignment: Alignment.topCenter,
                        padding: const EdgeInsets.only(top: 3),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            _clock(context, DateTime(2025, 1, 1, i)),
                            style: TextStyle(
                              color: InkColors.muted,
                              fontSize: 10,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              for (final day in widget.dates) Expanded(child: _column(day)),
            ],
          ),
        ),
      ),
    ),
  );
  Widget _column(DateTime day) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth;
      final slots = calendarSlots(widget.events, day);
      return Stack(
        children: [
          Column(
            children: [
              for (int hour = 0; hour < 24; hour++)
                Tooltip(
                  message:
                      'Add event at ${_clock(context, DateTime(day.year, day.month, day.day, hour))}',
                  child: InkWell(
                    onTap: () => widget.onCreate(
                      DateTime(day.year, day.month, day.day, hour),
                    ),
                    child: Container(
                      height: _hour,
                      decoration: BoxDecoration(
                        border: Border(
                          top: BorderSide(color: InkColors.line),
                          left: BorderSide(color: InkColors.line),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          for (final slot in slots)
            Positioned(
              top: slot.startMinute / 60 * _hour,
              left: slot.lane * width / slot.lanes + 1,
              width: math.max(1.0, width / slot.lanes - 2),
              height: math.min(
                24 * _hour - slot.startMinute / 60 * _hour,
                math.max(
                  14.0,
                  (slot.endMinute - slot.startMinute) / 60 * _hour - 1,
                ),
              ),
              child: Tooltip(
                message:
                    '${slot.event.title}\n${_eventTime(context, slot.event)}',
                child: Material(
                  color: _softRose,
                  borderRadius: BorderRadius.circular(4),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => widget.onEvent(slot.event),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      decoration: const BoxDecoration(
                        border: Border(
                          left: BorderSide(color: _roseText, width: 2),
                        ),
                      ),
                      alignment: Alignment.topLeft,
                      child: Text(
                        '${slot.event.title}\n${_eventTime(context, slot.event)}',
                        overflow: TextOverflow.clip,
                        style: const TextStyle(color: _roseText, fontSize: 11),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );
}

class _CalendarSearch extends StatefulWidget {
  const _CalendarSearch({required this.store, required this.reference});
  final PlannerStore store;
  final DateTime reference;
  @override
  State<_CalendarSearch> createState() => _CalendarSearchState();
}

class _CalendarSearchState extends State<_CalendarSearch> {
  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _filter(String text) =>
      setState(() => _query = text.trim().toLowerCase());

  @override
  Widget build(BuildContext context) {
    final entries =
        <({String title, String details, DateTime date, bool task})>[
              for (final event in widget.store.events)
                (
                  title: event.title,
                  details: event.description,
                  date: calendarSearchDate(event, widget.reference),
                  task: false,
                ),
              for (final task in widget.store.tasks)
                if (task.due != null)
                  (
                    title: task.title,
                    details: task.notes,
                    date: task.due!,
                    task: true,
                  ),
            ]
            .where(
              (e) => '${e.title} ${e.details}'.toLowerCase().contains(_query),
            )
            .toList()
          ..sort((a, b) => a.date.compareTo(b.date));
    final results = entries.isEmpty
        ? const Center(child: Text('No matching entries.'))
        : ListView.builder(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            itemCount: entries.length,
            itemBuilder: (context, i) {
              final entry = entries[i];
              return ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  entry.task ? Icons.check_box_outlined : Icons.event_outlined,
                ),
                title: Text(
                  entry.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  MaterialLocalizations.of(context).formatFullDate(entry.date),
                ),
                onTap: () => Navigator.pop(context, entry.date),
              );
            },
          );
    if (usePhoneLayout(context)) {
      return Scaffold(
        appBar: AppBar(
          leading: const CloseButton(),
          titleSpacing: 0,
          toolbarHeight: 72,
          title: Padding(
            padding: const EdgeInsets.only(right: 18),
            child: MobileSearchField(
              controller: _search,
              hint: 'Search calendar',
              autofocus: true,
              onChanged: _filter,
              onClear: () {
                _search.clear();
                _filter('');
              },
            ),
          ),
        ),
        body: SafeArea(
          top: false,
          minimum: const EdgeInsets.symmetric(horizontal: 18),
          child: results,
        ),
      );
    }
    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      title: Text('Search calendar', style: titleStyle(26)),
      content: SizedBox(
        width: 440,
        height: math.min(340.0, MediaQuery.sizeOf(context).height * .35),
        child: Column(
          children: [
            TextField(
              controller: _search,
              autofocus: true,
              textInputAction: TextInputAction.search,
              onChanged: _filter,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                labelText: 'Find an event or dated to-do',
              ),
            ),
            const SizedBox(height: 6),
            Expanded(child: results),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

class _EventEditor extends StatefulWidget {
  const _EventEditor({
    required this.store,
    required this.event,
    required this.at,
  });
  final PlannerStore store;
  final PlannerEvent? event;
  final DateTime at;
  @override
  State<_EventEditor> createState() => _EventEditorState();
}

class _EventEditorState extends State<_EventEditor> {
  late final TextEditingController _title, _description;
  final _titleFocus = FocusNode();
  final _dateErrorKey = GlobalKey();
  late DateTime _startDate, _endDate;
  late TimeOfDay _startTime, _endTime;
  late bool _allDay;
  late EventRepeat _repeat;
  DateTime? _repeatUntil;
  bool get _editingSeries =>
      widget.event != null && widget.event!.repeat != EventRepeat.none;
  String get _deleteLabel => _editingSeries ? 'Delete series' : 'Delete event';
  String? _titleError, _dateError;
  @override
  void initState() {
    super.initState();
    final event = widget.event;
    final start = event?.start ?? widget.at;
    final end = event?.end ?? start.add(const Duration(hours: 1));
    _title = TextEditingController(text: event?.title ?? '');
    _description = TextEditingController(text: event?.description ?? '');
    _allDay = event?.allDay ?? false;
    _repeat = event?.repeat ?? EventRepeat.none;
    _repeatUntil = event?.repeatUntil;
    _startDate = calendarDay(start);
    _endDate = _allDay ? moveDays(end, -1) : calendarDay(end);
    _startTime = _allDay
        ? const TimeOfDay(hour: 9, minute: 0)
        : TimeOfDay.fromDateTime(start);
    _endTime = _allDay
        ? const TimeOfDay(hour: 10, minute: 0)
        : TimeOfDay.fromDateTime(end);
  }

  @override
  void dispose() {
    _title.dispose();
    _titleFocus.dispose();
    _description.dispose();
    super.dispose();
  }

  DateTime _combine(DateTime date, TimeOfDay time) =>
      DateTime(date.year, date.month, date.day, time.hour, time.minute);
  DateTime get _start =>
      _allDay ? _startDate : _combine(_startDate, _startTime);
  DateTime get _end =>
      _allDay ? moveDays(_endDate, 1) : _combine(_endDate, _endTime);

  Future<void> _pickDate(bool start) async {
    final day = await showPlannerDatePicker(
      context: context,
      initialDate: start ? _startDate : _endDate,
      firstDate: DateTime(1),
      lastDate: DateTime(9999, 12, 31),
    );
    if (day == null || !mounted) return;
    setState(() {
      if (start) {
        final span = civilDayDistance(_startDate, _endDate);
        _startDate = day;
        _endDate = moveDays(day, math.max(span, 0));
      } else {
        _endDate = day;
      }
      _dateError = null;
    });
  }

  Future<void> _pickTime(bool start) async {
    final time = await showPlannerTimePicker(
      context: context,
      initialTime: start ? _startTime : _endTime,
    );
    if (time == null || !mounted) return;
    setState(() {
      if (start) {
        final oldDuration = _end.difference(_start);
        _startTime = time;
        if (!_end.isAfter(_start)) {
          final end = _start.add(
            oldDuration > Duration.zero
                ? oldDuration
                : const Duration(hours: 1),
          );
          _endDate = calendarDay(end);
          _endTime = TimeOfDay.fromDateTime(end);
        }
      } else {
        _endTime = time;
      }
      _dateError = null;
    });
  }

  void _save() {
    final title = _title.text.trim();
    setState(() {
      _titleError = title.isEmpty ? 'Give this event a title.' : null;
      _dateError = _end.isAfter(_start)
          ? null
          : (_allDay
                ? 'The last day must be on or after the first day.'
                : 'Choose an end time after the start.');
      if (_repeat != EventRepeat.none &&
          _repeatUntil != null &&
          _repeatUntil!.isBefore(_startDate)) {
        _dateError = 'The series end date must be on or after the first day.';
      }
    });
    if (_titleError != null) {
      _titleFocus.requestFocus();
      return;
    }
    if (_dateError != null) {
      FocusScope.of(context).unfocus();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final error = _dateErrorKey.currentContext;
        if (error != null) Scrollable.ensureVisible(error, alignment: .5);
      });
      return;
    }
    final event = PlannerEvent(
      id: widget.event?.id ?? newId(),
      title: title,
      start: _start,
      end: _end,
      allDay: _allDay,
      description: _description.text.trim(),
      repeat: _repeat,
      repeatUntil: _repeat == EventRepeat.none ? null : _repeatUntil,
    );
    widget.store.saveEvent(event);
    Navigator.pop(context, _start);
  }

  Future<void> _delete() async {
    final event = widget.event;
    if (event == null) return;
    final confirmed = await confirmPlannerAction(
      context,
      title: _editingSeries ? 'Delete entire series?' : 'Delete event?',
      message: _editingSeries
          ? 'Remove every occurrence of “${event.title}”, including past dates?'
          : 'Remove “${event.title}” from your calendar?',
      confirm: _deleteLabel,
      cancel: 'Keep event',
    );
    if (mounted && confirmed) {
      widget.store.deleteEvent(event.id);
      Navigator.pop(context);
    }
  }

  Widget _dateRow(bool start) {
    final date = start ? _startDate : _endDate;
    final time = start ? _startTime : _endTime;
    final loc = MaterialLocalizations.of(context);
    final label = start ? 'Starts' : (_allDay ? 'Last day' : 'Ends');
    if (isAppleMobile(context)) {
      Widget picker(String action, String value, VoidCallback onPressed) =>
          Tooltip(
            message: action,
            child: ios.CupertinoButton(
              onPressed: onPressed,
              color: InkColors.pale,
              foregroundColor: InkColors.plum,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Text(
                value,
                style: const TextStyle(fontFamily: 'DM Sans', fontSize: 16),
              ),
            ),
          );
      return Row(
        children: [
          Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(width: 8),
          Expanded(
            child: Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 4,
              children: [
                picker(
                  start ? 'Start date' : 'End date',
                  loc.formatShortDate(date),
                  () => _pickDate(start),
                ),
                if (!_allDay)
                  picker(
                    start ? 'Start time' : 'End time',
                    time.format(context),
                    () => _pickTime(start),
                  ),
              ],
            ),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            Tooltip(
              message: start ? 'Start date' : 'End date',
              child: OutlinedButton.icon(
                onPressed: () => _pickDate(start),
                icon: const Icon(Icons.calendar_today_outlined, size: 16),
                label: Text(loc.formatCompactDate(date)),
              ),
            ),
            if (!_allDay)
              Tooltip(
                message: start ? 'Start time' : 'End time',
                child: OutlinedButton.icon(
                  onPressed: () => _pickTime(start),
                  icon: const Icon(Icons.schedule, size: 16),
                  label: Text(time.format(context)),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Future<void> _chooseSeriesEnd() async {
    final current = _repeatUntil;
    final date = await showPlannerDatePicker(
      context: context,
      helpText: 'Last repeat date',
      firstDate: _startDate,
      lastDate: DateTime(9999, 12, 31),
      initialDate: current != null && !current.isBefore(_startDate)
          ? current
          : _startDate,
    );
    if (date != null && mounted) {
      setState(() {
        _repeatUntil = date;
        _dateError = null;
      });
    }
  }

  static const _frequencies = {
    EventRepeat.none: 'Does not repeat',
    EventRepeat.daily: 'Daily',
    EventRepeat.weekly: 'Weekly',
    EventRepeat.monthly: 'Monthly',
  };

  void _setRepeat(EventRepeat? repeat) {
    if (repeat == null || !mounted) return;
    setState(() {
      _repeat = repeat;
      _dateError = null;
    });
  }

  Future<void> _chooseRepeat() async {
    FocusScope.of(context).unfocus();
    _setRepeat(
      await ios.showCupertinoModalPopup<EventRepeat>(
        context: context,
        builder: (context) => ios.CupertinoActionSheet(
          title: const Text('Repeat'),
          actions: [
            for (final entry in _frequencies.entries)
              ios.CupertinoActionSheetAction(
                isDefaultAction: entry.key == _repeat,
                onPressed: () => Navigator.pop(context, entry.key),
                child: Text(entry.value),
              ),
          ],
          cancelButton: ios.CupertinoActionSheetAction(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
        ),
      ),
    );
  }

  Widget _repeatFields() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (isAppleMobile(context))
        ios.CupertinoButton(
          onPressed: _chooseRepeat,
          padding: EdgeInsets.zero,
          foregroundColor: InkColors.plum,
          child: Row(
            children: [
              const Text('Repeat', style: TextStyle(color: InkColors.ink)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(_frequencies[_repeat]!, textAlign: TextAlign.end),
              ),
              const SizedBox(width: 6),
              const Icon(ios.CupertinoIcons.chevron_down, size: 16),
            ],
          ),
        )
      else
        DropdownButtonFormField<EventRepeat>(
          initialValue: _repeat,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'Repeat',
            prefixIcon: Icon(Icons.repeat, size: 18),
          ),
          items: [
            for (final entry in _frequencies.entries)
              DropdownMenuItem(value: entry.key, child: Text(entry.value)),
          ],
          onChanged: _setRepeat,
        ),
      if (_repeat != EventRepeat.none) ...[
        const SizedBox(height: 4),
        if (_repeat == EventRepeat.monthly)
          Text(
            'Repeats on day ${_startDate.day} in months with that date.',
            style: TextStyle(fontSize: 12, color: InkColors.muted),
          ),
        Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              _repeatUntil == null
                  ? 'No end date'
                  : 'Through ${MaterialLocalizations.of(context).formatCompactDate(_repeatUntil!)}',
            ),
            TextButton(
              onPressed: _chooseSeriesEnd,
              child: Text(
                _repeatUntil == null ? 'Set end date' : 'Change end date',
              ),
            ),
            if (_repeatUntil != null)
              IconButton(
                tooltip: 'Remove end date',
                icon: const Icon(Icons.close, size: 16),
                onPressed: () => setState(() {
                  _repeatUntil = null;
                  _dateError = null;
                }),
              ),
          ],
        ),
      ],
    ],
  );

  @override
  Widget build(BuildContext context) => PlannerEditor(
    title: widget.event == null
        ? 'Add event'
        : _editingSeries
        ? 'Edit series'
        : 'Edit event',
    width: 420,
    submit: _repeat != EventRepeat.none || _editingSeries
        ? 'Save series'
        : 'Save event',
    onSubmit: _save,
    destructive: widget.event == null
        ? null
        : usePhoneLayout(context)
        ? TextButton.icon(
            onPressed: _delete,
            icon: const Icon(Icons.delete_outline),
            label: Text(_deleteLabel),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
          )
        : IconButton(
            onPressed: _delete,
            tooltip: _deleteLabel,
            icon: Icon(
              Icons.delete_outline,
              color: Theme.of(context).colorScheme.error,
            ),
          ),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_editingSeries)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              'Changes apply to every occurrence, including past dates.',
              style: TextStyle(color: InkColors.muted),
            ),
          ),
        PlannerTextField(
          controller: _title,
          focusNode: _titleFocus,
          autofocus: widget.event == null,
          textInputAction: TextInputAction.done,
          decoration: InputDecoration(
            labelText: 'Event title',
            errorText: _titleError,
          ),
          onChanged: (_) {
            if (_titleError != null) setState(() => _titleError = null);
          },
        ),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          title: const Text('All day'),
          value: _allDay,
          onChanged: (value) => setState(() {
            if (value &&
                _endTime.hour == 0 &&
                _endTime.minute == 0 &&
                _endDate.isAfter(_startDate)) {
              _endDate = moveDays(_endDate, -1);
            }
            _allDay = value;
            if (!value && !_end.isAfter(_start)) {
              final end = _start.add(const Duration(hours: 1));
              _endDate = calendarDay(end);
              _endTime = TimeOfDay.fromDateTime(end);
            }
            _dateError = null;
          }),
        ),
        _dateRow(true),
        const SizedBox(height: 8),
        _dateRow(false),
        const SizedBox(height: 14),
        _repeatFields(),
        if (_dateError != null)
          Padding(
            key: _dateErrorKey,
            padding: const EdgeInsets.only(top: 6),
            child: Semantics(
              liveRegion: true,
              child: Text(
                _dateError!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          ),
        const SizedBox(height: 14),
        PlannerTextField(
          controller: _description,
          minLines: 2,
          maxLines: 4,
          decoration: const InputDecoration(
            labelText: 'Description',
            alignLabelWithHint: true,
          ),
        ),
      ],
    ),
  );
}
