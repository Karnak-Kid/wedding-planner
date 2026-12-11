import 'package:material_ui/material_ui.dart';

import '../design.dart';
import '../planner.dart';

/// A searchable notebook shared by all layouts.
class NotesPage extends StatefulWidget {
  const NotesPage({super.key, required this.store});
  final PlannerStore store;

  @override
  State<NotesPage> createState() => _NotesPageState();
}

class _NotesPageState extends State<NotesPage> {
  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _clear() {
    _search.clear();
    setState(() => _query = '');
  }

  Future<void> _addNote() async {
    final before = widget.store.notes.length;
    await showNoteEditor(context, widget.store);
    if (mounted && _query.isNotEmpty && widget.store.notes.length > before) {
      _clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.store,
      builder: (context, _) {
        final notes = widget.store.notes.where((note) {
          return note.title.toLowerCase().contains(_query) ||
              note.body.toLowerCase().contains(_query);
        }).toList()..sort((a, b) => b.updated.compareTo(a.updated));
        return _PageFrame(
          builder: (context, width) {
            final columns = width >= 880
                ? 3
                : width >= 570
                ? 2
                : 1;
            final cardWidth = (width - 14 * (columns - 1)) / columns;
            return [
              _PageHeading(
                title: 'Notes',
                description: 'Keep your ideas, vendor details, and little reminders together.',
                action: 'New note',
                onPressed: _addNote,
              ),
              const SizedBox(height: 28),
              TextField(
                controller: _search,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: 'Search notes',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _search.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          onPressed: _clear,
                          icon: const Icon(Icons.close_rounded),
                        ),
                ),
                onChanged: (value) =>
                    setState(() => _query = value.trim().toLowerCase()),
              ),
              const SizedBox(height: 25),
              _SectionTitle(
                _query.isEmpty ? 'Your notebook' : 'Search results',
                notes.length,
              ),
              const SizedBox(height: 14),
              if (notes.isEmpty)
                _EmptyPanel(
                  icon: _query.isEmpty
                      ? Icons.edit_note_rounded
                      : Icons.search_off_rounded,
                  title: _query.isEmpty
                      ? 'A place for your first idea'
                      : 'No matching notes',
                  text: _query.isEmpty
                      ? 'Start with a question for your venue, a menu idea, or a detail you want to remember.'
                      : 'Try a different word from the title or text of your note.',
                  action: _query.isEmpty ? 'Write a note' : 'Clear search',
                  onPressed: _query.isEmpty ? _addNote : _clear,
                )
              else
                Wrap(
                  spacing: 14,
                  runSpacing: 14,
                  children: [
                    for (final note in notes)
                      SizedBox(
                        width: cardWidth,
                        child: _NoteCard(
                          key: ValueKey(note.id),
                          note: note,
                          onPressed: () =>
                              showNoteEditor(context, widget.store, note: note),
                        ),
                      ),
                  ],
                ),
            ];
          },
        );
      },
    );
  }
}

class _NoteCard extends StatelessWidget {
  const _NoteCard({super.key, required this.note, required this.onPressed});
  final PlannerNote note;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final locale = MaterialLocalizations.of(context);
    final edited = DateUtils.isSameDay(note.updated, DateTime.now())
        ? 'Today, ${locale.formatTimeOfDay(TimeOfDay.fromDateTime(note.updated), alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context))}'
        : locale.formatShortDate(note.updated);
    return Material(
      color: InkColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: InkColors.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPressed,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.notes_rounded,
                    color: InkColors.rose,
                    size: 20,
                  ),
                  const Spacer(),
                  Semantics(
                    label: 'Edit note',
                    child: const Icon(
                      Icons.north_east_rounded,
                      size: 16,
                      color: InkColors.muted,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                note.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: titleStyle(23),
              ),
              const SizedBox(height: 8),
              Text(
                note.body.isEmpty ? 'Open to add details.' : note.body,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 14,
                  height: 1.5,
                  color: InkColors.muted,
                ),
              ),
              const SizedBox(height: 20),
              Text(
                'Edited $edited',
                style: const TextStyle(fontSize: 12, color: InkColors.muted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

enum _TaskFilter { open, completed, all }

/// Dated entries here also appear in the planner calendar.
class TasksPage extends StatefulWidget {
  const TasksPage({super.key, required this.store});
  final PlannerStore store;
  @override
  State<TasksPage> createState() => _TasksPageState();
}

class _TasksPageState extends State<TasksPage> {
  _TaskFilter _filter = _TaskFilter.open;

  Future<void> _addTask() async {
    final before = widget.store.tasks.length;
    await showTaskEditor(context, widget.store);
    if (mounted &&
        _filter == _TaskFilter.completed &&
        widget.store.tasks.length > before) {
      setState(() => _filter = _TaskFilter.open);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.store,
      builder: (context, _) {
        final all = widget.store.tasks;
        final openCount = all.where((t) => !t.done).length;
        final doneCount = all.length - openCount;
        final today = DateUtils.dateOnly(DateTime.now());
        final groups = <String, List<PlannerTask>>{
          'Overdue': [],
          'Today': [],
          'Upcoming': [],
          'No due date': [],
          'Completed': [],
        };
        for (final task in all) {
          if ((_filter == _TaskFilter.open && task.done) ||
              (_filter == _TaskFilter.completed && !task.done)) {
            continue;
          }
          final due = task.due;
          final group = task.done
              ? 'Completed'
              : due == null
              ? 'No due date'
              : DateUtils.isSameDay(due, today)
              ? 'Today'
              : due.isBefore(today)
              ? 'Overdue'
              : 'Upcoming';
          groups[group]!.add(task);
        }
        for (final tasks in groups.values) {
          tasks.sort((a, b) {
            final ad = a.due, bd = b.due;
            if (ad == null && bd != null) return 1;
            if (ad != null && bd == null) return -1;
            final dates = ad != null && bd != null ? ad.compareTo(bd) : 0;
            return dates != 0
                ? dates
                : a.title.toLowerCase().compareTo(b.title.toLowerCase());
          });
        }
        return _PageFrame(
          builder: (context, width) => [
            _PageHeading(
              title: 'To-dos',
              description: 'Plan your next steps. Add a due date to see a to-do on your calendar.',
              action: 'Add to-do',
              onPressed: _addTask,
            ),
            const SizedBox(height: 25),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final entry in <_TaskFilter, String>{
                  _TaskFilter.open: 'Open · $openCount',
                  _TaskFilter.completed: 'Completed · $doneCount',
                  _TaskFilter.all: 'All · ${all.length}',
                }.entries)
                  ChoiceChip(
                    label: Text(entry.value),
                    selected: _filter == entry.key,
                    showCheckmark: false,
                    selectedColor: InkColors.pale,
                    onSelected: (_) => setState(() => _filter = entry.key),
                  ),
              ],
            ),
            const SizedBox(height: 25),
            if (groups.values.every((group) => group.isEmpty))
              _EmptyPanel(
                icon: Icons.checklist_rounded,
                title: _filter == _TaskFilter.completed
                    ? 'No completed to-dos yet'
                    : all.isNotEmpty
                    ? 'You’re all caught up'
                    : 'What’s the first thing to do?',
                text: _filter == _TaskFilter.completed
                    ? 'Check off a to-do and you’ll find it here.'
                    : all.isNotEmpty
                    ? 'All your to-dos are complete. You can add another whenever you’re ready.'
                    : 'Add a to-do for your next call, appointment, or decision.',
                action: _filter == _TaskFilter.completed
                    ? 'View open to-dos'
                    : 'Add a to-do',
                onPressed: _filter == _TaskFilter.completed
                    ? () => setState(() => _filter = _TaskFilter.open)
                    : _addTask,
              ),
            for (final entry in groups.entries.where(
              (entry) => entry.value.isNotEmpty,
            )) ...[
              _SectionTitle(entry.key, entry.value.length),
              const SizedBox(height: 11),
              Material(
                color: InkColors.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: const BorderSide(color: InkColors.line),
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    for (var i = 0; i < entry.value.length; i++) ...[
                      if (i > 0)
                        const Divider(height: 1, color: InkColors.line),
                      _TaskRow(
                        key: ValueKey(entry.value[i].id),
                        task: entry.value[i],
                        store: widget.store,
                        overdue: entry.key == 'Overdue',
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 25),
            ],
          ],
        );
      },
    );
  }
}

class _TaskRow extends StatelessWidget {
  const _TaskRow({
    super.key,
    required this.task,
    required this.store,
    required this.overdue,
  });
  final PlannerTask task;
  final PlannerStore store;
  final bool overdue;
  @override
  Widget build(BuildContext context) {
    final due = task.due;
    return InkWell(
      onTap: () => showTaskEditor(context, store, task: task),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(7, 10, 15, 10),
        child: Row(
          children: [
            Checkbox(
              value: task.done,
              semanticLabel: task.done
                  ? 'Reopen ${task.title}'
                  : 'Complete ${task.title}',
              onChanged: (value) =>
                  store.saveTask(task.copyWith(done: value ?? false)),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    task.title,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: task.done ? InkColors.muted : InkColors.ink,
                      decoration: task.done ? TextDecoration.lineThrough : null,
                    ),
                  ),
                  if (task.notes.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      task.notes,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        color: InkColors.muted,
                      ),
                    ),
                  ],
                  if (due != null) ...[
                    const SizedBox(height: 5),
                    Row(
                      children: [
                        Icon(
                          Icons.calendar_today_outlined,
                          size: 13,
                          color: overdue ? InkColors.rose : InkColors.muted,
                        ),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            MaterialLocalizations.of(context)
                                .formatShortDate(due),
                            style: TextStyle(
                              color: overdue ? InkColors.rose : InkColors.muted,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            const Icon(
              Icons.chevron_right_rounded,
              size: 19,
              color: InkColors.muted,
            ),
          ],
        ),
      ),
    );
  }
}

class _PageFrame extends StatelessWidget {
  const _PageFrame({required this.builder});
  final List<Widget> Function(BuildContext context, double width) builder;
  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final padding = constraints.maxWidth >= 850
            ? 36.0
            : constraints.maxWidth >= 500
            ? 26.0
            : 18.0;
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(padding, 28, padding, 36),
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1340),
              child: LayoutBuilder(
                builder: (context, inner) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: builder(context, inner.maxWidth),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _PageHeading extends StatelessWidget {
  const _PageHeading({
    required this.title,
    required this.description,
    required this.action,
    required this.onPressed,
  });
  final String title, description, action;
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) {
    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'PLANNING STUDIO',
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.9,
            color: InkColors.rose,
          ),
        ),
        const SizedBox(height: 8),
        Text(title, style: titleStyle(42)),
        const SizedBox(height: 7),
        Text(
          description,
          style: const TextStyle(
            color: InkColors.muted,
            fontSize: 15,
            height: 1.5,
          ),
        ),
      ],
    );
    final button = FilledButton.icon(
      onPressed: onPressed,
      icon: const Icon(Icons.add_rounded, size: 18),
      label: Text(action),
    );
    return LayoutBuilder(
      builder: (context, box) => box.maxWidth < 540
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [heading, const SizedBox(height: 16), button],
            )
          : Row(
              children: [
                Expanded(child: heading),
                const SizedBox(width: 16),
                button,
              ],
            ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title, this.count);
  final String title;
  final int count;
  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Flexible(child: Text(title, style: titleStyle(24))),
        const SizedBox(width: 9),
        DecoratedBox(
          decoration: BoxDecoration(
            color: InkColors.pale,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            child: Text(
              '$count',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: InkColors.plum,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _EmptyPanel extends StatelessWidget {
  const _EmptyPanel({
    required this.icon,
    required this.title,
    required this.text,
    required this.action,
    required this.onPressed,
  });
  final IconData icon;
  final String title, text, action;
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
      decoration: BoxDecoration(
        color: InkColors.surface,
        border: Border.all(color: InkColors.line),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          CircleAvatar(
            radius: 24,
            backgroundColor: InkColors.pale,
            child: Icon(icon, color: InkColors.plum),
          ),
          const SizedBox(height: 16),
          Text(title, textAlign: TextAlign.center, style: titleStyle(26)),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Text(
              text,
              textAlign: TextAlign.center,
              style: const TextStyle(height: 1.5, color: InkColors.muted),
            ),
          ),
          const SizedBox(height: 14),
          OutlinedButton(onPressed: onPressed, child: Text(action)),
        ],
      ),
    );
  }
}

Future<void> showNoteEditor(
  BuildContext context,
  PlannerStore store, {
  PlannerNote? note,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _NoteEditor(store: store, note: note),
  );
}

class _NoteEditor extends StatefulWidget {
  const _NoteEditor({required this.store, this.note});
  final PlannerStore store;
  final PlannerNote? note;
  @override
  State<_NoteEditor> createState() => _NoteEditorState();
}

class _NoteEditorState extends State<_NoteEditor> {
  late final _title = TextEditingController(text: widget.note?.title ?? '');
  late final _body = TextEditingController(text: widget.note?.body ?? '');
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  void _save() {
    final title = _title.text.trim();
    if (title.isEmpty) {
      setState(() => _error = 'Give your note a title.');
      return;
    }
    widget.store.saveNote(
      PlannerNote(
        id: widget.note?.id ?? newId(),
        title: title,
        body: _body.text.trim(),
        updated: DateTime.now(),
      ),
    );
    Navigator.pop(context);
  }

  Future<void> _delete() async {
    final note = widget.note;
    if (note == null) return;
    final confirmed = await _confirmDelete(context, 'note', note.title);
    if (!mounted || !confirmed) return;
    widget.store.deleteNote(note.id);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      title: Text(
        widget.note == null ? 'New note' : 'Edit note',
        style: titleStyle(30),
      ),
      content: SizedBox(
        width: 520,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PlannerTextField(
              controller: _title,
              autofocus: widget.note == null,
              textInputAction: TextInputAction.next,
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              decoration: InputDecoration(
                labelText: 'Title',
                hintText: 'e.g. Flowers for the ceremony',
                errorText: _error,
              ),
            ),
            const SizedBox(height: 18),
            PlannerTextField(
              controller: _body,
              minLines: 5,
              maxLines: 10,
              textInputAction: TextInputAction.newline,
              decoration: const InputDecoration(
                labelText: 'Note',
                alignLabelWithHint: true,
                hintText: 'Write down the details…',
              ),
            ),
          ],
        ),
      ),
      actions: [
        if (widget.note != null)
          TextButton(
            onPressed: _delete,
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            child: const Text('Delete'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _save, child: const Text('Save note')),
      ],
    );
  }
}

/// Shared by the calendar and the to-do list. The optional date pre-fills a new
/// to-do. An existing undated to-do stays undated until a date is chosen.
Future<void> showTaskEditor(
  BuildContext context,
  PlannerStore store, {
  PlannerTask? task,
  DateTime? date,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _TaskEditor(store: store, task: task, date: date),
  );
}

class _TaskEditor extends StatefulWidget {
  const _TaskEditor({required this.store, this.task, this.date});
  final PlannerStore store;
  final PlannerTask? task;
  final DateTime? date;
  @override
  State<_TaskEditor> createState() => _TaskEditorState();
}

class _TaskEditorState extends State<_TaskEditor> {
  late final _title = TextEditingController(text: widget.task?.title ?? '');
  late final _notes = TextEditingController(text: widget.task?.notes ?? '');
  late DateTime? _due = widget.task == null ? widget.date : widget.task!.due;
  late bool _done = widget.task?.done ?? false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final initial = _due ?? DateTime.now();
    final first = initial.year < 1900
        ? DateTime(initial.year, 1, 1)
        : DateTime(1900);
    final last = initial.year > 2200
        ? DateTime(initial.year, 12, 31)
        : DateTime(2200, 12, 31);
    final chosen = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: first,
      lastDate: last,
      helpText: 'Choose due date',
    );
    if (chosen != null && mounted) {
      setState(() => _due = DateUtils.dateOnly(chosen));
    }
  }

  void _save() {
    final title = _title.text.trim();
    if (title.isEmpty) {
      setState(() => _error = 'Give your to-do a title.');
      return;
    }
    widget.store.saveTask(
      PlannerTask(
        id: widget.task?.id ?? newId(),
        title: title,
        notes: _notes.text.trim(),
        done: _done,
        due: _due == null ? null : DateUtils.dateOnly(_due!),
      ),
    );
    Navigator.pop(context);
  }

  Future<void> _delete() async {
    final task = widget.task;
    if (task == null) return;
    final confirmed = await _confirmDelete(context, 'to-do', task.title);
    if (!mounted || !confirmed) return;
    widget.store.deleteTask(task.id);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      title: Text(
        widget.task == null ? 'New to-do' : 'Edit to-do',
        style: titleStyle(30),
      ),
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PlannerTextField(
              controller: _title,
              autofocus: widget.task == null,
              textInputAction: TextInputAction.next,
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              decoration: InputDecoration(
                labelText: 'Title',
                hintText: 'e.g. Confirm the guest count',
                errorText: _error,
              ),
            ),
            const SizedBox(height: 18),
            PlannerTextField(
              controller: _notes,
              minLines: 2,
              maxLines: 5,
              textInputAction: TextInputAction.newline,
              decoration: const InputDecoration(
                labelText: 'Details (optional)',
                alignLabelWithHint: true,
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'Due date',
              style: TextStyle(
                color: InkColors.ink,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 5),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _pickDate,
                    icon: const Icon(Icons.calendar_today_outlined, size: 17),
                    label: Text(
                      _due == null
                          ? 'Choose date'
                          : MaterialLocalizations.of(context)
                                .formatShortDate(_due!),
                    ),
                  ),
                ),
                if (_due != null)
                  IconButton(
                    tooltip: 'Remove due date',
                    onPressed: () => setState(() => _due = null),
                    icon: const Icon(Icons.close_rounded),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            const Text(
              'Dated to-dos appear on your calendar.',
              style: TextStyle(fontSize: 12, color: InkColors.muted),
            ),
            if (widget.task != null) ...[
              const SizedBox(height: 10),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _done,
                onChanged: (value) => setState(() => _done = value ?? false),
                title: const Text('Completed'),
                controlAffinity: ListTileControlAffinity.leading,
              ),
            ],
          ],
        ),
      ),
      actions: [
        if (widget.task != null)
          TextButton(
            onPressed: _delete,
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            child: const Text('Delete'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _save, child: const Text('Save to-do')),
      ],
    );
  }
}

Future<bool> _confirmDelete(
  BuildContext context,
  String kind,
  String title,
) async {
  return await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          scrollable: true,
          title: Text('Delete this $kind?', style: titleStyle(26)),
          content: Text('“$title” will be permanently deleted.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(dialogContext).colorScheme.error,
              ),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Delete'),
            ),
          ],
        ),
      ) ??
      false;
}
