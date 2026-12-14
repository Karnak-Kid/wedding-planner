import 'package:cupertino_ui/cupertino_ui.dart' as ios;
import 'package:material_ui/material_ui.dart';

import '../design.dart';
import '../mobile.dart';
import 'active_members.dart';
import 'event_book.dart';
import 'event_picker.dart';

class EventBar extends StatelessWidget {
  const EventBar({
    super.key,
    required this.book,
    required this.wide,
    required this.settings,
  });
  final EventBook book;
  final bool wide;
  final VoidCallback settings;

  @override
  Widget build(BuildContext context) {
    final event = book.active, store = event.store;
    final apple = isAppleMobile(context);
    final width = MediaQuery.sizeOf(context).width;
    final largeText = MediaQuery.textScalerOf(context).scale(12) >= 16;
    final compact = event.shared && (largeText || !wide && width < 430);
    final manage = event.shared ? 'Manage access' : 'Share event';
    void share() => showEventPicker(context, book, sharing: true);
    return Material(
      color: wide ? InkColors.surface : InkColors.canvas,
      shape: wide
          ? const Border(bottom: BorderSide(color: InkColors.line))
          : null,
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: wide ? 24 : 6,
          vertical: wide ? 6 : 2,
        ),
        child: Row(
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: Tooltip(
                  message: 'My events',
                  child: InkWell(
                    onTap: () => showEventPicker(context, book),
                    borderRadius: BorderRadius.circular(12),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 48),
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: compact ? 4 : 10,
                          vertical: 4,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (!wide && !compact) ...[
                              const FlowerMark(size: 27),
                              const SizedBox(width: 9),
                            ],
                            Flexible(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'My events',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: InkColors.muted,
                                    ),
                                  ),
                                  Text(
                                    store.weddingName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: titleStyle(wide ? 21 : 18)
                                        .copyWith(color: InkColors.plum),
                                  ),
                                ],
                              ),
                            ),
                            SizedBox(width: compact ? 2 : 6),
                            Icon(
                              Icons.expand_more_rounded,
                              color: InkColors.plum,
                              size: compact ? 16 : 20,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            ListenableBuilder(
              listenable: store,
              builder: (_, _) {
                final (label, icon, color) = store.storageError != null
                    ? ('Unsaved', Icons.error_outline_rounded, InkColors.rose)
                    : store.saving
                    ? ('Saving…', Icons.sync, InkColors.muted)
                    : switch (event.status) {
                        EventSync.local => (
                          'Private',
                          Icons.lock_outline_rounded,
                          InkColors.sage,
                        ),
                        EventSync.live => (
                          'Live',
                          Icons.cloud_done_outlined,
                          InkColors.sage,
                        ),
                        EventSync.pending => (
                          'Syncing',
                          Icons.cloud_upload_outlined,
                          InkColors.muted,
                        ),
                        EventSync.connecting => (
                          'Connecting',
                          Icons.sync,
                          InkColors.muted,
                        ),
                        EventSync.offline => (
                          'Offline',
                          Icons.cloud_off_rounded,
                          InkColors.rose,
                        ),
                        EventSync.conflict => (
                          'Review edits',
                          Icons.sync_problem_rounded,
                          InkColors.rose,
                        ),
                        _ => (
                          'Check access',
                          Icons.error_outline,
                          InkColors.rose,
                        ),
                      };
                return Tooltip(
                  message: event.error ?? label,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icon, size: 17, color: color, semanticLabel: label),
                      if (!compact && (wide || !largeText && width >= 370)) ...[
                        const SizedBox(width: 5),
                        ExcludeSemantics(
                          child: Text(
                            label,
                            style: TextStyle(
                              color: color,
                              fontWeight: FontWeight.w600,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
            if (event.shared) ...[
              SizedBox(width: wide ? 12 : 4),
              ActiveMembersButton(book: book, wide: wide),
            ],
            if (wide && !compact) ...[
              SizedBox(width: event.shared ? 8 : 18),
              FilledButton.tonalIcon(
                onPressed: share,
                icon: const Icon(Icons.group_add_outlined, size: 18),
                label: Text(manage),
              ),
              const SizedBox(width: 6),
            ] else
              IconButton(
                tooltip: manage,
                onPressed: share,
                color: InkColors.plum,
                icon: Icon(
                  apple
                      ? ios.CupertinoIcons.person_badge_plus
                      : Icons.group_add_outlined,
                  size: 22,
                ),
              ),
            if (!wide)
              IconButton(
                tooltip: 'Planner settings',
                onPressed: settings,
                color: InkColors.plum,
                icon: Icon(
                  apple ? ios.CupertinoIcons.gear_alt : Icons.settings_outlined,
                  size: 23,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class EventNotice extends StatelessWidget {
  const EventNotice({super.key, required this.book});
  final EventBook book;
  @override
  Widget build(BuildContext context) {
    final event = book.active;
    final message = switch (event.status) {
      EventSync.conflict => 'You both changed the same details. Review both versions before syncing.',
      EventSync.error => event.error ?? 'An update needs attention.',
      EventSync.offline =>
        'Offline. Edits stay on this device until you reconnect.',
      _ => null,
    };
    if (message == null) return const SizedBox.shrink();
    return Material(
      color: InkColors.pale,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Text(message, style: const TextStyle(fontSize: 13)),
              ),
            ),
            TextButton(
              onPressed: () => showEventPicker(context, book, sharing: true),
              child: const Text('Review'),
            ),
          ],
        ),
      ),
    );
  }
}

class LostAccess extends StatelessWidget {
  const LostAccess({super.key, required this.book});
  final EventBook book;
  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.lock_outline_rounded,
                size: 42,
                color: InkColors.plum,
              ),
              const SizedBox(height: 18),
              Text('Event unavailable', style: titleStyle(28)),
              const SizedBox(height: 8),
              const Text(
                'This device no longer has access. Ask the owner for another invite or choose a different event.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 22),
              FilledButton(
                onPressed: () => showEventPicker(context, book),
                child: const Text('My events'),
              ),
              TextButton(
                onPressed: () => showEventPicker(context, book, sharing: true),
                child: const Text('Manage access'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
