import 'package:cupertino_ui/cupertino_ui.dart' as ios;
import 'package:material_ui/material_ui.dart';

import '../design.dart';
import '../mobile.dart';
import 'event_book.dart';

class ActiveMembersButton extends StatelessWidget {
  const ActiveMembersButton({
    super.key,
    required this.book,
    required this.wide,
  });
  final EventBook book;
  final bool wide;

  void _show(BuildContext context) {
    const route = RouteSettings(name: 'event-presence');
    final panel = _Panel(book: book, eventId: book.active.id);
    if (usePhoneLayout(context)) {
      showModalBottomSheet<void>(
        context: context,
        routeSettings: route,
        useSafeArea: true,
        isScrollControlled: true,
        showDragHandle: true,
        backgroundColor: InkColors.surface,
        builder: (_) => SafeArea(top: false, child: panel),
      );
    } else {
      showDialog<void>(
        context: context,
        routeSettings: route,
        builder: (_) => Dialog(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(padding: const EdgeInsets.only(top: 12), child: panel),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final members = book.activeNow;
    final label = switch (members?.length) {
      null => 'Active now · Unavailable',
      1 => 'Active now · 1 device',
      final count => 'Active now · $count devices',
    };
    return Semantics(
      button: true,
      label: label,
      child: Tooltip(
        message: label,
        excludeFromSemantics: true,
        child: InkWell(
          onTap: () => _show(context),
          borderRadius: BorderRadius.circular(24),
          child: ExcludeSemantics(
            child: Container(
              constraints: const BoxConstraints(minWidth: 48),
              height: 48,
              padding: const EdgeInsets.symmetric(horizontal: 5),
              alignment: Alignment.center,
              child: members == null || members.isEmpty
                  ? const Icon(
                      Icons.people_outline_rounded,
                      color: InkColors.muted,
                    )
                  : _stack(members),
            ),
          ),
        ),
      ),
    );
  }

  Widget _stack(List<EventMember> members) {
    // Keep another device visible when the group needs a count badge.
    final me = book.currentMemberId;
    final ordered = [
      ...members.where((member) => member.id != me),
      ...members.where((member) => member.id == me),
    ];
    final slots = wide ? 3 : 2;
    final visible = members.length > slots ? slots - 1 : members.length;
    final avatars = [
      for (final member in ordered.take(visible))
        _Avatar(member, self: member.id == me),
      if (visible < members.length)
        _Avatar(null, extra: members.length - visible),
    ];
    const spacing = 27.0;
    return SizedBox(
      width: 34 + spacing * (avatars.length - 1),
      height: 34,
      child: Stack(
        children: [
          for (final (i, avatar) in avatars.indexed)
            Positioned(left: i * spacing, child: avatar),
          const Positioned(bottom: 0, right: 0, child: _OnlineDot()),
        ],
      ),
    );
  }
}

class _OnlineDot extends StatelessWidget {
  const _OnlineDot();
  @override
  Widget build(BuildContext context) => Container(
    width: 12,
    height: 12,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: const Color(0xff39805b),
      border: Border.all(color: InkColors.surface, width: 2),
    ),
  );
}

class _Avatar extends StatelessWidget {
  const _Avatar(
    this.member, {
    this.self = false,
    this.extra = 0,
    this.size = 34,
  });
  final EventMember? member;
  final bool self;
  final int extra;
  final double size;

  String _initials(String name) {
    final words = name.trim().split(RegExp(r'\s+'));
    if (words.first.isEmpty) return '?';
    final first = words.first.characters.first;
    final last = words.length > 1 ? words.last.characters.first : '';
    return '$first$last'.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final color = extra > 0
        ? InkColors.pale
        : self
        ? InkColors.plum
        : member!.owner
        ? InkColors.sage
        : InkColors.rose;
    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: InkColors.surface, width: 2),
        color: color,
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          extra > 0 ? '+$extra' : _initials(member!.name),
          style: TextStyle(
            color: extra > 0 ? InkColors.plum : Colors.white,
            fontWeight: FontWeight.w700,
            fontSize: size * .36,
          ),
        ),
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.book, required this.eventId});
  final EventBook book;
  final String eventId;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: book,
    builder: (context, _) {
      final event = book.active;
      final members =
          event.id == eventId &&
              event.shared &&
              event.status != EventSync.denied
          ? book.activeNow
          : null;
      final me = book.currentMemberId;
      final subtitle = switch (members?.length) {
        null => 'The active device list is unavailable.',
        0 => 'No active devices',
        1 when members!.single.id == me => 'Just you',
        1 => '1 device',
        final count => '$count devices',
      };
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 22, right: 10),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text('Active now', style: titleStyle(26)),
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  onPressed: () => Navigator.pop(context),
                  icon: Icon(
                    isAppleMobile(context)
                        ? ios.CupertinoIcons.xmark_circle_fill
                        : Icons.close_rounded,
                  ),
                  color: InkColors.muted,
                ),
              ],
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(22, 0, 22, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      subtitle,
                      style: const TextStyle(color: InkColors.muted),
                    ),
                  ),
                  for (final member in members ?? const <EventMember>[]) ...[
                    const Divider(height: 24),
                    _Device(member, self: member.id == me),
                  ],
                ],
              ),
            ),
          ),
        ],
      );
    },
  );
}

class _Device extends StatelessWidget {
  const _Device(this.member, {required this.self});
  final EventMember member;
  final bool self;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Row(
      children: [
        ExcludeSemantics(
          child: Stack(
            children: [
              _Avatar(member, self: self, size: 46),
              const Positioned(bottom: 1, right: 1, child: _OnlineDot()),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                member.name,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 3),
              Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    member.owner ? 'Owner' : 'Editor',
                    style: const TextStyle(color: InkColors.muted),
                  ),
                  if (self)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: InkColors.pale,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: const Text(
                        'You',
                        style: TextStyle(
                          color: InkColors.plum,
                          fontWeight: FontWeight.w600,
                          fontSize: 12,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
