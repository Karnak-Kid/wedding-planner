import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart' as ios;
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../design.dart';
import '../mobile.dart';
import 'event_api.dart' show AccessCode;
import 'event_book.dart';

part 'picker_forms.dart';
part 'picker_sharing.dart';

/// One route for all event actions, including when changing the active plan.
Future<void> showEventPicker(
  BuildContext context,
  EventBook book, {
  bool sharing = false,
}) => showPlannerEditor<void>(
  context: context,
  builder: (_) => _EventPicker(book: book, sharing: sharing),
);

enum _Page { list, create, join, share }

typedef _Action = Future<void> Function(Future<void> Function() work);

class _EventPicker extends StatefulWidget {
  const _EventPicker({required this.book, required this.sharing});
  final EventBook book;
  final bool sharing;

  @override
  State<_EventPicker> createState() => _EventPickerState();
}

class _EventPickerState extends State<_EventPicker> {
  late _Page _page = widget.sharing ? _Page.share : _Page.list;
  final _errorKey = GlobalKey();
  String? _error;
  bool _busy = false;
  bool get _atRoot => _page == _Page.list || widget.sharing;
  EventBook get _book => widget.book;

  void _open(_Page page) {
    FocusScope.of(context).unfocus();
    setState(() {
      _error = null;
      _page = page;
    });
  }

  void _back() {
    if (_atRoot) {
      Navigator.of(context).pop();
    } else {
      _open(_Page.list);
    }
  }

  Future<void> _run(Future<void> Function() work, {bool close = false}) async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    final navigator = Navigator.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await work();
      if (close && mounted) navigator.pop();
    } catch (error) {
      if (!mounted) return;
      _error = error is EventFailure
          ? error.message
          : 'Couldn’t finish that action. Please try again.';
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final target = _errorKey.currentContext;
        if (target != null) Scrollable.ensureVisible(target);
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _switch(Future<void> Function() work) => _run(work, close: true);

  Future<void> _remove(EventEntry entry) async {
    final confirmed = await confirmPlannerAction(
      context,
      title: 'Delete this event?',
      message:
          '“${entry.store.weddingName}” and all its details will be deleted from this device. Export a backup first to keep a copy.',
      confirm: 'Delete event',
    );
    if (mounted && confirmed) {
      await _run(() => _book.removeLocal(entry.id));
    }
  }

  Widget _contents() => switch (_page) {
    _Page.list => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _Hint(
          'Each event has its own budget, calendar, to-dos, notes and guests.',
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          children: [
            _Primary(
              'New event',
              icon: Icons.add,
              onPressed: () => _open(_Page.create),
            ),
            OutlinedButton.icon(
              onPressed: () => _open(_Page.join),
              icon: const Icon(Icons.link_rounded, size: 19),
              label: const Text('Join event'),
            ),
          ],
        ),
        const SizedBox(height: 22),
        for (final entry in [
          _book.active,
          ..._book.events.where((event) => event.id != _book.active.id),
        ])
          _EventCard(
            key: ValueKey(entry.id),
            event: entry,
            selected: entry.id == _book.active.id,
            onOpen: () => _switch(() => _book.select(entry.id)),
            onShare: () => _open(_Page.share),
            onDelete: () => _remove(entry),
          ),
      ],
    ),
    _Page.create => _CreateEvent(book: _book, submit: _switch),
    _Page.join => _AccessForm(book: _book, join: true, submit: _switch),
    _Page.share => _Sharing(
      key: ValueKey(_book.active.id),
      book: _book,
      run: _run,
      leave: _switch,
    ),
  };

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _book,
    builder: (context, _) => _frame(context),
  );

  Widget _frame(BuildContext context) {
    final phone = usePhoneLayout(context);
    final header = switch (_page) {
      _Page.list => 'My events',
      _Page.create => 'New event',
      _Page.join => 'Join event',
      _Page.share =>
        widget.book.active.shared ? 'Manage access' : 'Share event',
    };
    final body = Column(
      mainAxisSize: phone ? MainAxisSize.max : MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(phone ? 14 : 24, 8, 8, 8),
          child: Row(
            children: [
              if (_atRoot) ...[
                const FlowerMark(size: 28),
                const SizedBox(width: 10),
              ] else
                IconButton(
                  tooltip: 'Back to events',
                  onPressed: _busy ? null : _back,
                  icon: Icon(
                    isAppleMobile(context)
                        ? ios.CupertinoIcons.back
                        : Icons.arrow_back_rounded,
                  ),
                ),
              Expanded(
                child: Semantics(
                  header: true,
                  namesRoute: true,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(header, style: titleStyle(phone ? 26 : 30)),
                    ),
                  ),
                ),
              ),
              if (isAppleMobile(context))
                ios.CupertinoButton(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  foregroundColor: InkColors.plum,
                  onPressed: _busy ? null : () => Navigator.pop(context),
                  child: const Text('Close'),
                )
              else
                IconButton(
                  tooltip: 'Close',
                  onPressed: _busy ? null : () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded),
                ),
            ],
          ),
        ),
        if (_busy)
          const LinearProgressIndicator(minHeight: 2)
        else
          const Divider(height: 2),
        Flexible(
          child: AbsorbPointer(
            absorbing: _busy,
            child: SingleChildScrollView(
              // Switching from the setup form to access management should
              // always reveal the invitation action, even with a keyboard up.
              key: ValueKey((
                _page,
                _page == _Page.share && _book.active.shared,
              )),
              padding: EdgeInsets.all(phone ? 18 : 24),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _contents(),
                      if (_error != null)
                        Padding(
                          key: _errorKey,
                          padding: const EdgeInsets.only(top: 14),
                          child: Semantics(
                            liveRegion: true,
                            child: Text(
                              _error!,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
    return PopScope(
      canPop: !_busy && _atRoot,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && !_busy && !_atRoot) _back();
      },
      child: phone
          ? Scaffold(body: SafeArea(child: body))
          : Dialog(
              insetPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 20,
              ),
              backgroundColor: InkColors.canvas,
              clipBehavior: Clip.antiAlias,
              constraints: const BoxConstraints(maxWidth: 560),
              child: body,
            ),
    );
  }
}

String _statusFor(EventEntry entry) => switch (entry.status) {
  EventSync.local => 'Private',
  EventSync.connecting => 'Connecting…',
  EventSync.live => 'Live',
  EventSync.pending => 'Changes pending',
  EventSync.offline => 'Offline',
  EventSync.conflict => 'Review changes',
  EventSync.denied => 'Access ended',
  EventSync.error => 'Sync issue',
};

class _EventCard extends StatelessWidget {
  const _EventCard({
    super.key,
    required this.event,
    required this.selected,
    required this.onOpen,
    required this.onShare,
    required this.onDelete,
  });
  final EventEntry event;
  final bool selected;
  final VoidCallback onOpen, onShare, onDelete;

  @override
  Widget build(BuildContext context) {
    final date = event.store.weddingDate;
    final name = event.store.weddingName;
    final color = selected ? InkColors.plum : InkColors.muted;
    final detail = [
      if (date != null) DateFormat.yMMMd().format(date),
      if (event.shared) event.owner ? 'Owner' : 'Editor',
      _statusFor(event),
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: InkColors.surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: selected ? InkColors.plum : InkColors.line,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              selected: selected,
              button: true,
              child: InkWell(
                onTap: onOpen,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 16,
                  ),
                  child: Row(
                    children: [
                      CircleAvatar(
                        backgroundColor: selected
                            ? InkColors.pale
                            : InkColors.canvas,
                        foregroundColor: color,
                        child: Icon(
                          event.shared
                              ? Icons.people_outline_rounded
                              : Icons.lock_outline_rounded,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(name, style: titleStyle(21)),
                            const SizedBox(height: 5),
                            _Hint(detail.join(' · ')),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Icon(
                        selected
                            ? Icons.check_circle_rounded
                            : Icons.chevron_right_rounded,
                        color: color,
                        semanticLabel: selected ? 'Current event' : null,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (selected) ...[
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: TextButton.icon(
                        onPressed: onShare,
                        icon: Icon(
                          event.shared
                              ? Icons.manage_accounts_outlined
                              : Icons.person_add_alt_1_outlined,
                          size: 19,
                        ),
                        label: Text(
                          event.shared ? 'Manage access' : 'Share event',
                        ),
                      ),
                    ),
                    if (!event.shared)
                      IconButton(
                        tooltip: 'Delete event',
                        color: InkColors.muted,
                        onPressed: onDelete,
                        icon: const Icon(
                          Icons.delete_outline_rounded,
                          size: 20,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Hint extends StatelessWidget {
  const _Hint(this.message);
  final String message;
  @override
  Widget build(BuildContext context) => Text(
    message,
    style: const TextStyle(fontSize: 14, height: 1.45, color: InkColors.muted),
  );
}

class _Primary extends StatelessWidget {
  const _Primary(this.label, {required this.icon, required this.onPressed});
  final String label;
  final IconData icon;
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) {
    final text = Text(
      label,
      textAlign: TextAlign.center,
      style: const TextStyle(fontWeight: FontWeight.w600),
    );
    if (isAppleMobile(context)) {
      return ios.CupertinoButton(
        color: InkColors.plum,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        onPressed: onPressed,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 19),
            const SizedBox(width: 7),
            Flexible(child: text),
          ],
        ),
      );
    }
    return FilledButton.icon(
      icon: Icon(icon, size: 19),
      label: text,
      onPressed: onPressed,
    );
  }
}
