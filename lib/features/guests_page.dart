import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../design.dart';
import '../guest_csv.dart';
import '../planner.dart';

String _side(GuestSide side) => side == GuestSide.bride ? 'Bride' : 'Groom';
String _people(int n) => '$n ${n == 1 ? 'guest' : 'guests'}';
const _starInk = Color(0xff765019);
const _starTint = Color(0xfffbf1dd);
typedef _ImportDecision = ({bool replace, Map<int, String?> matches});

class GuestsPage extends StatefulWidget {
  const GuestsPage({
    super.key,
    required this.store,
    this.pickCsv = pickGuestCsv,
    this.exportCsv = exportGuestCsv,
  });

  final PlannerStore store;
  final Future<List<WeddingGuest>?> Function() pickCsv;
  final Future<bool> Function(List<WeddingGuest>) exportCsv;

  @override
  State<GuestsPage> createState() => _GuestsPageState();
}

class _GuestsPageState extends State<GuestsPage> {
  final _search = TextEditingController();
  final _keyboardGuestFocus = FocusNode();
  String? _keyboardGuest;
  String _query = '';
  GuestSide? _visibleSide;
  bool _likelyOnly = false;
  bool _working = false;

  @override
  void dispose() {
    _keyboardGuestFocus.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _edit(GuestSide side, [WeddingGuest? guest]) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _GuestEditor(
        store: widget.store,
        side: side,
        guest: guest,
        initiallyStarred: _likelyOnly,
      ),
    );
    if (mounted && saved == true && _query.isNotEmpty) _clearSearch();
  }

  void _clearSearch() {
    _search.clear();
    setState(() => _query = '');
  }

  void _selectGuestView({required bool likelyOnly}) {
    if (_likelyOnly != likelyOnly) setState(() => _likelyOnly = likelyOnly);
  }

  void _message(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _fileAction(bool importing) async {
    if (_working) return;
    setState(() => _working = true);
    try {
      if (importing) {
        final incoming = await widget.pickCsv();
        if (!mounted || incoming == null) return;
        final decision = await showDialog<_ImportDecision>(
          context: context,
          builder: (_) =>
              _ImportPreview(store: widget.store, incoming: incoming),
        );
        if (!mounted || decision == null) return;
        widget.store.importGuests(
          incoming,
          replace: decision.replace,
          matches: decision.matches,
        );
        _clearSearch();
        _message(
          'Guest list imported. ${_people(widget.store.totalGuestCount)} in total.',
        );
      } else {
        final saved = await widget.exportCsv(widget.store.guestsForExport);
        if (saved && mounted) _message('Guest list exported.');
      }
    } catch (error) {
      if (!mounted) return;
      final details = error is FormatException
          ? error.message
          : error.toString();
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: Text(
            importing
                ? 'Couldn’t import this CSV'
                : 'Couldn’t export the guest list',
          ),
          content: Text(
            importing ? '$details\n\nYour guest list is unchanged.' : details,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _formatHelp() => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Guest CSV format'),
      scrollable: true,
      content: const SizedBox(
        width: 440,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Use one row per guest. Include name and side in the header. Enter bride or groom for the side.',
            ),
            SizedBox(height: 12),
            Text(
              'Use the optional additional_guests column for the number of companions. Leave it blank if the guest is coming alone.',
            ),
            SizedBox(height: 12),
            Text(
              'Enter yes or no in likely_to_come to set or clear a guest’s star. When merging, a blank cell or a missing column keeps the matched guest’s star. New guests start unstarred if the value is blank.',
            ),
            SizedBox(height: 12),
            Text(
              'Imports match by name and side, ignoring capitalization and extra spaces. A match updates the guest’s companion count. A new name or a different side adds a guest. If a name appears more than once on the same side, you can choose which guest to update.',
            ),
            SizedBox(height: 16),
            SelectableText(
              'name,side,additional_guests,likely_to_come\nAvery Samir,bride,2,yes\nAlex Hassan,groom,0,no',
              style: TextStyle(fontFamily: 'monospace', fontSize: 13),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.store,
    builder: (context, _) => LayoutBuilder(
      builder: (context, constraints) {
        final outer = constraints.maxWidth;
        final inset = math.max(
          outer >= 850
              ? 36.0
              : outer >= 500
              ? 26.0
              : 18.0,
          (outer - 1340) / 2,
        );
        final width = outer - 2 * inset;
        final tallText = MediaQuery.textScalerOf(context).scale(16) > 22;
        final wide = width >= 650 && !tallText;
        Widget sideList(GuestSide side) {
          final all = widget.store.orderedGuests(side);
          final guests = _likelyOnly
              ? all.where((g) => g.starred).toList()
              : all;
          final headcount = guests.fold<int>(0, (n, g) => n + g.headcount);
          final list = _query.isEmpty
              ? guests
              : guests
                    .where((g) => g.name.toLowerCase().contains(_query))
                    .toList();
          void move(int from, int to) {
            if (from == to || to < 0 || to >= list.length) return;
            // Indexes describe the visible list. Use IDs to keep the operation
            // on the intended guests when a search hides intervening names.
            widget.store.reorderGuest(
              list[from].id,
              relativeToId: list[to].id,
              after: to > from,
            );
          }

          void moveWithKeyboard(int from, int to) {
            _keyboardGuest = list[from].id;
            move(from, to);
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && _keyboardGuestFocus.context != null) {
                _keyboardGuestFocus.requestFocus();
              }
            });
          }

          return SliverMainAxisGroup(
            slivers: [
              SliverToBoxAdapter(
                child: _ListHeader(
                  side: side,
                  headcount: headcount,
                  onAdd: () => _edit(side),
                  entries: list.length,
                  searching: _query.isNotEmpty,
                ),
              ),
              if (list.isEmpty)
                SliverToBoxAdapter(
                  child: _EmptyList(
                    searching: _query.isNotEmpty,
                    likelyOnly: _likelyOnly,
                    onAdd: () => _edit(side),
                    onClear: _clearSearch,
                  ),
                )
              else
                SliverReorderableList(
                  key: ValueKey(side),
                  itemCount: list.length,
                  onReorderItem: move,
                  proxyDecorator: (child, index, animation) => AnimatedBuilder(
                    animation: animation,
                    child: child,
                    builder: (context, child) => Material(
                      type: MaterialType.transparency,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          boxShadow: [
                            BoxShadow(
                              color: InkColors.plum.withValues(
                                alpha: .18 * animation.value,
                              ),
                              blurRadius: 10,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: child,
                      ),
                    ),
                  ),
                  itemBuilder: (_, i) {
                    final guest = list[i];
                    return CallbackShortcuts(
                      key: ValueKey(guest.id),
                      bindings: {
                        if (i > 0)
                          const SingleActivator(
                            LogicalKeyboardKey.arrowUp,
                            alt: true,
                          ): () =>
                              moveWithKeyboard(i, i - 1),
                        if (i + 1 < list.length)
                          const SingleActivator(
                            LogicalKeyboardKey.arrowDown,
                            alt: true,
                          ): () =>
                              moveWithKeyboard(i, i + 1),
                      },
                      child: _GuestRow(
                        guest: guest,
                        focusNode: _keyboardGuest == guest.id
                            ? _keyboardGuestFocus
                            : null,
                        reorderIndex: list.length > 1 ? i : null,
                        onToggleStar: () => widget.store.setGuestStarred(
                          guest.id,
                          !guest.starred,
                        ),
                        onEdit: () => _edit(side, guest),
                      ),
                    );
                  },
                ),
            ],
          );
        }

        final title = Column(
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
            Text('Guest list', style: titleStyle(wide ? 42 : 36)),
            const SizedBox(height: 6),
            const Text(
              'Star a guest to count them and their companions as likely to come. Drag the left grip to reorder the list.',
              style: TextStyle(color: InkColors.muted, fontSize: 15),
            ),
          ],
        );
        final add = FilledButton.icon(
          icon: const Icon(Icons.person_add_alt_1_outlined, size: 19),
          onPressed: () =>
              _edit(wide ? GuestSide.bride : _visibleSide ?? GuestSide.bride),
          label: const Text('Add guest'),
        );
        final summary = [
          _GuestViewButton(
            label: 'Full total',
            count: widget.store.totalGuestCount,
            icon: Icons.people_outline,
            accent: InkColors.plum,
            tint: InkColors.pale,
            selected: !_likelyOnly,
            onTap: () => _selectGuestView(likelyOnly: false),
          ),
          _GuestViewButton(
            label: 'Likely to come',
            count: widget.store.likelyGuestCount,
            icon: Icons.star_rounded,
            accent: _starInk,
            tint: _starTint,
            selected: _likelyOnly,
            onTap: () => _selectGuestView(likelyOnly: true),
          ),
        ];
        final search = TextField(
          controller: _search,
          textInputAction: TextInputAction.search,
          onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
          decoration: InputDecoration(
            hintText: 'Search guest names',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: _search.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear search',
                    onPressed: _clearSearch,
                    icon: const Icon(Icons.close_rounded),
                  ),
          ),
        );
        final files = Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            OutlinedButton.icon(
              icon: const Icon(Icons.file_upload_outlined, size: 17),
              onPressed: _working ? null : () => _fileAction(true),
              label: const Text('Import CSV'),
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.file_download_outlined, size: 17),
              onPressed: _working ? null : () => _fileAction(false),
              label: const Text('Export CSV'),
            ),
            IconButton(
              tooltip: 'CSV format',
              onPressed: _formatHelp,
              icon: const Icon(Icons.info_outline_rounded, size: 20),
            ),
          ],
        );
        return CustomScrollView(
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(inset, 28, inset, 40),
              sliver: SliverMainAxisGroup(
                slivers: [
                  SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (wide)
                          Row(
                            children: [
                              Expanded(child: title),
                              const SizedBox(width: 16),
                              add,
                            ],
                          )
                        else ...[
                          title,
                          const SizedBox(height: 14),
                          Align(alignment: Alignment.centerLeft, child: add),
                        ],
                        const SizedBox(height: 22),
                        if (tallText || width < 310)
                          ...summary.map(
                            (card) => Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: card,
                            ),
                          )
                        else
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (final card in summary) ...[
                                if (card != summary.first)
                                  SizedBox(width: wide ? 12 : 6),
                                Expanded(child: card),
                              ],
                            ],
                          ),
                        const SizedBox(height: 22),
                        if (wide)
                          Row(
                            children: [
                              Expanded(child: search),
                              const SizedBox(width: 14),
                              files,
                            ],
                          )
                        else ...[
                          search,
                          const SizedBox(height: 9),
                          files,
                        ],
                        const SizedBox(height: 18),
                        if (!wide) ...[
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              for (final side in <GuestSide?>[
                                null,
                                ...GuestSide.values,
                              ])
                                ChoiceChip(
                                  label: Text(
                                    side == null ? 'Both lists' : _side(side),
                                  ),
                                  selected: _visibleSide == side,
                                  onSelected: (_) =>
                                      setState(() => _visibleSide = side),
                                ),
                            ],
                          ),
                          const SizedBox(height: 12),
                        ],
                      ],
                    ),
                  ),
                  if (wide)
                    // Share the page scroll, but let each list size its own cards.
                    SliverCrossAxisGroup(
                      slivers: [
                        for (final side in GuestSide.values)
                          SliverPadding(
                            padding: side == GuestSide.bride
                                ? const EdgeInsets.only(right: 9)
                                : const EdgeInsets.only(left: 9),
                            sliver: sideList(side),
                          ),
                      ],
                    )
                  else
                    for (final side in GuestSide.values.where(
                      (s) => _visibleSide == null || _visibleSide == s,
                    )) ...[
                      sideList(side),
                      const SliverToBoxAdapter(child: SizedBox(height: 16)),
                    ],
                ],
              ),
            ),
          ],
        );
      },
    ),
  );
}

class _GuestViewButton extends StatelessWidget {
  const _GuestViewButton({
    required this.label,
    required this.count,
    required this.icon,
    required this.accent,
    required this.tint,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final int count;
  final IconData icon;
  final Color accent, tint;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final foreground = selected ? Colors.white : accent;
    return Semantics(
      label: '$label, ${_people(count)}',
      button: true,
      selected: selected,
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: selected ? accent : tint,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(icon, color: foreground, size: 17),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        label,
                        style: TextStyle(
                          fontSize: 13,
                          color: foreground,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Row(
                  children: [
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            '$count',
                            style: titleStyle(31).copyWith(color: foreground),
                          ),
                        ),
                      ),
                    ),
                    if (selected)
                      Icon(Icons.check_rounded, size: 20, color: foreground),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ListHeader extends StatelessWidget {
  const _ListHeader({
    required this.side,
    required this.headcount,
    required this.entries,
    required this.searching,
    required this.onAdd,
  });
  final GuestSide side;
  final int headcount;
  final int entries;
  final bool searching;
  final VoidCallback onAdd;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(2, 2, 0, 8),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                container: true,
                header: true,
                label: '${_side(side)}’s list, ${_people(headcount)}',
                excludeSemantics: true,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 2,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('${_side(side)}’s list', style: titleStyle(26)),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: side == GuestSide.bride
                            ? InkColors.pale
                            : const Color(0xffe8ede6),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Text(
                        '$headcount',
                        style: TextStyle(
                          color: side == GuestSide.bride
                              ? InkColors.plum
                              : InkColors.sage,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (searching)
                Text(
                  '$entries ${entries == 1 ? 'match' : 'matches'}',
                  style: const TextStyle(fontSize: 13, color: InkColors.muted),
                ),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Add to ${_side(side).toLowerCase()}’s list',
          icon: const Icon(
            Icons.person_add_alt_1_outlined,
            color: InkColors.plum,
          ),
          onPressed: onAdd,
        ),
      ],
    ),
  );
}

class _EmptyList extends StatelessWidget {
  const _EmptyList({
    required this.searching,
    required this.likelyOnly,
    required this.onAdd,
    required this.onClear,
  });
  final bool searching, likelyOnly;
  final VoidCallback onAdd, onClear;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
    decoration: BoxDecoration(
      color: InkColors.surface,
      border: Border.all(color: InkColors.line),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Column(
      children: [
        Icon(
          searching
              ? Icons.search_off_rounded
              : likelyOnly
              ? Icons.star_border_rounded
              : Icons.people_outline_rounded,
          color: InkColors.muted,
        ),
        const SizedBox(height: 6),
        Text(
          searching
              ? (likelyOnly
                    ? 'No matching starred guests'
                    : 'No matching guests')
              : (likelyOnly
                    ? 'No starred guests on this side yet'
                    : 'No guests on this side yet'),
          textAlign: TextAlign.center,
        ),
        if (searching || !likelyOnly)
          TextButton(
            onPressed: searching ? onClear : onAdd,
            child: Text(searching ? 'Clear search' : 'Add the first guest'),
          ),
      ],
    ),
  );
}

class _GuestRow extends StatelessWidget {
  const _GuestRow({
    required this.guest,
    required this.reorderIndex,
    this.focusNode,
    required this.onEdit,
    required this.onToggleStar,
  });
  final WeddingGuest guest;
  final int? reorderIndex;
  static const _gripWidth = 48.0;
  final FocusNode? focusNode;
  final VoidCallback onEdit;
  final VoidCallback onToggleStar;

  String get _editLabel {
    final label = 'Edit ${guest.name}, ${_side(guest.side)}’s list';
    final count = guest.additionalGuests;
    if (count == 0) return label;
    return '$label, $count ${count == 1 ? 'companion' : 'companions'}';
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 7),
    child: Material(
      color: InkColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: const BorderSide(color: InkColors.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Padding(
            padding: EdgeInsets.only(
              left: (reorderIndex == null ? 0 : _gripWidth) + 48,
            ),
            child: Semantics(
              container: true,
              button: true,
              excludeSemantics: true,
              label: _editLabel,
              hint: reorderIndex != null
                  ? 'Use Alt and the up or down arrow to reorder with a keyboard.'
                  : null,
              onTap: onEdit,
              child: InkWell(
                focusNode: focusNode,
                mouseCursor: SystemMouseCursors.click,
                onTap: onEdit,
                child: Container(
                  constraints: const BoxConstraints(minHeight: 48),
                  padding: EdgeInsets.fromLTRB(2, 12, 13, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          guest.name,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                      if (guest.additionalGuests > 0) ...[
                        const SizedBox(width: 8),
                        Text(
                          '+${guest.additionalGuests}',
                          style: const TextStyle(
                            color: InkColors.plum,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(width: 4),
                      ],
                      const Icon(
                        Icons.chevron_right_rounded,
                        size: 17,
                        color: InkColors.muted,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: reorderIndex == null ? 0 : _gripWidth,
            top: 0,
            bottom: 0,
            width: 48,
            child: Center(
              child: Semantics(
                container: true,
                button: true,
                toggled: guest.starred,
                excludeSemantics: true,
                label: '${guest.starred ? 'Unstar' : 'Star'} ${guest.name}',
                onTap: onToggleStar,
                child: IconButton(
                  constraints: const BoxConstraints.tightFor(
                    width: 48,
                    height: 48,
                  ),
                  tooltip: '${guest.starred ? 'Unstar' : 'Star'} ${guest.name}',
                  onPressed: onToggleStar,
                  icon: Icon(
                    guest.starred
                        ? Icons.star_rounded
                        : Icons.star_border_rounded,
                    size: 21,
                    color: guest.starred ? _starInk : InkColors.muted,
                  ),
                ),
              ),
            ),
          ),
          if (reorderIndex case final index?)
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: _gripWidth,
              child: Semantics(
                container: true,
                label: 'Reorder ${guest.name}',
                child: Tooltip(
                  message: 'Drag to reorder',
                  triggerMode: TooltipTriggerMode.manual,
                  excludeFromSemantics: true,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.grab,
                    child: ReorderableDragStartListener(
                      index: index,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: InkColors.pale.withValues(alpha: .30),
                          border: const Border(
                            right: BorderSide(color: InkColors.line),
                          ),
                        ),
                        child: const Center(
                          child: Icon(
                            Icons.drag_indicator_rounded,
                            size: 20,
                            color: InkColors.muted,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class _GuestEditor extends StatefulWidget {
  const _GuestEditor({
    required this.store,
    required this.side,
    required this.initiallyStarred,
    this.guest,
  });
  final PlannerStore store;
  final GuestSide side;
  final bool initiallyStarred;
  final WeddingGuest? guest;
  @override
  State<_GuestEditor> createState() => _GuestEditorState();
}

class _GuestEditorState extends State<_GuestEditor> {
  late final _name = TextEditingController(text: widget.guest?.name ?? '');
  late final _extras = TextEditingController(
    text: '${widget.guest?.additionalGuests ?? 0}',
  );
  late GuestSide _guestSide = widget.side;
  late bool _starred = widget.guest?.starred ?? widget.initiallyStarred;
  String? _nameError, _countError;
  int? get _count {
    final text = _extras.text.trim();
    if (!RegExp(r'^\d+$').hasMatch(text)) return null;
    final n = int.tryParse(text);
    return n != null && n <= WeddingGuest.maxAdditionalGuests ? n : null;
  }

  @override
  void dispose() {
    _name.dispose();
    _extras.dispose();
    super.dispose();
  }

  void _step(int change) {
    final next = ((_count ?? 0) + change).clamp(
      0,
      WeddingGuest.maxAdditionalGuests,
    );
    final text = next.toString();
    setState(() {
      _countError = null;
      _extras.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    });
  }

  void _save() {
    final name = _name.text.trim();
    final extras = _count;
    if (name.isEmpty || extras == null) {
      setState(() {
        _nameError = name.isEmpty ? 'Enter a guest name.' : null;
        _countError = extras == null
            ? 'Enter a whole number from 0 to 1,000,000.'
            : null;
      });
      return;
    }
    widget.store.saveGuest(
      WeddingGuest(
        id: widget.guest?.id ?? newId(),
        name: name,
        side: _guestSide,
        additionalGuests: extras,
        starred: _starred,
      ),
    );
    Navigator.pop(context, true);
  }

  Future<void> _remove() async {
    final guest = widget.guest!;
    final remove = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('Remove this guest?'),
        content: Text(
          guest.additionalGuests == 0
              ? 'Remove ${guest.name} from the guest list?'
              : 'Remove ${guest.name} and ${guest.additionalGuests} ${guest.additionalGuests == 1 ? 'companion' : 'companions'} from the guest list?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep guest'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove guest'),
          ),
        ],
      ),
    );
    if (remove == true && mounted) {
      widget.store.removeGuest(guest.id);
      Navigator.pop(context, true);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
    title: Text(widget.guest == null ? 'New guest' : 'Edit guest'),
    content: SizedBox(
      width: 420,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PlannerTextField(
            controller: _name,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(
              labelText: 'Guest name',
              errorText: _nameError,
            ),
            onChanged: (_) {
              if (_nameError != null) setState(() => _nameError = null);
            },
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<GuestSide>(
            initialValue: _guestSide,
            decoration: const InputDecoration(labelText: 'Side'),
            items: [
              for (final side in GuestSide.values)
                DropdownMenuItem(value: side, child: Text(_side(side))),
            ],
            onChanged: (side) {
              if (side != null) setState(() => _guestSide = side);
            },
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _extras,
            keyboardType: TextInputType.number,
            textAlign: TextAlign.center,
            decoration: InputDecoration(
              labelText: 'Additional guests',
              errorText: _countError,
              prefixIcon: IconButton(
                tooltip: 'Remove one companion',
                onPressed: (_count ?? 0) == 0 ? null : () => _step(-1),
                icon: const Icon(Icons.remove_rounded),
              ),
              suffixIcon: IconButton(
                tooltip: 'Add one companion',
                onPressed: _count == WeddingGuest.maxAdditionalGuests
                    ? null
                    : () => _step(1),
                icon: const Icon(Icons.add_rounded),
              ),
            ),
            onChanged: (_) => setState(() => _countError = null),
            onSubmitted: (_) => _save(),
          ),
          const SizedBox(height: 9),
          const Text(
            'Count only people coming with this guest.',
            style: TextStyle(color: InkColors.muted, fontSize: 13),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Star this guest'),
            subtitle: const Text(
              'Include this guest and their companions in Likely to come.',
            ),
            value: _starred,
            onChanged: (value) => setState(() => _starred = value),
          ),
        ],
      ),
    ),
    actions: [
      if (widget.guest != null)
        TextButton(onPressed: _remove, child: const Text('Remove')),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: _save, child: const Text('Save guest')),
    ],
  );
}

class _ImportPreview extends StatefulWidget {
  const _ImportPreview({required this.store, required this.incoming});
  final PlannerStore store;
  final List<WeddingGuest> incoming;
  @override
  State<_ImportPreview> createState() => _ImportPreviewState();
}

class _ImportPreviewState extends State<_ImportPreview> {
  bool _replace = false;
  final _matches = <int, String?>{};

  int get _fileHeadcount =>
      widget.incoming.fold(0, (total, guest) => total + guest.headcount);

  String _withCompanions(String label, WeddingGuest guest) =>
      guest.additionalGuests == 0
      ? label
      : '$label · +${guest.additionalGuests}';

  void _finish() {
    final replace = _replace || widget.store.guests.isEmpty;
    Navigator.pop<_ImportDecision>(context, (
      replace: replace,
      matches: replace ? const {} : Map.of(_matches),
    ));
  }

  Future<void> _accept() async {
    if (!_replace || widget.store.guests.isEmpty) {
      _finish();
      return;
    }
    final replace = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('Replace the entire guest list?'),
        content: Text(
          'Your current list includes ${_people(widget.store.totalGuestCount)}. Replacing it with this file will give you a total of ${_people(_fileHeadcount)}.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Go back'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Replace guest list'),
          ),
        ],
      ),
    );
    if (mounted && replace == true) _finish();
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final incoming = widget.incoming;
    final replace = _replace || store.guests.isEmpty;
    final preview = store.previewGuestImport(
      incoming,
      replace: replace,
      matches: replace ? const {} : _matches,
    );
    final positions = {
      if (preview.choices.isNotEmpty)
        for (final side in GuestSide.values)
          for (final (i, guest) in store.orderedGuests(side).indexed)
            guest.id: i + 1,
    };
    final assigned = _matches.values.nonNulls.toSet();
    int sideCount(GuestSide side) => preview.guests
        .where((g) => g.side == side)
        .fold(0, (n, g) => n + g.headcount);
    final bride = sideCount(GuestSide.bride),
        groom = sideCount(GuestSide.groom);
    final likely = preview.guests
        .where((guest) => guest.starred)
        .fold<int>(0, (n, guest) => n + guest.headcount);
    return AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      title: const Text('Review CSV import'),
      content: SizedBox(
        width: 450,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Guests in this file · $_fileHeadcount',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            if (incoming.isNotEmpty) ...[
              const SizedBox(height: 5),
              Text(
                incoming
                        .take(3)
                        .map((g) => _withCompanions(g.name, g))
                        .join(', ') +
                    (incoming.length > 3 ? ' …' : ''),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: InkColors.muted),
              ),
            ],
            const SizedBox(height: 16),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Replace entire guest list'),
              value: _replace,
              onChanged: (value) => setState(() => _replace = value),
            ),
            Text(
              _replace
                  ? 'This file will replace both lists. Each side will use the file’s row order and likely-to-come values. Blank values leave guests unstarred.'
                  : store.guests.isEmpty
                  ? 'Each side will follow the file’s row order.'
                  : 'Imports match by name and side, ignoring capitalization and extra spaces.',
              style: const TextStyle(color: InkColors.muted),
            ),
            if (preview.choices.isNotEmpty) ...[
              const SizedBox(height: 16),
              const Text(
                'Choose matching guests',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              const Text(
                'For each entry below, choose the guest to update or add a new guest.',
              ),
              for (final entry in preview.choices.entries) ...[
                const SizedBox(height: 12),
                Text(
                  _withCompanions(
                    'File entry ${entry.key + 1} · ${incoming[entry.key].name} · ${_side(incoming[entry.key].side)}',
                    incoming[entry.key],
                  ),
                ),
                DropdownButton<int>(
                  key: ValueKey('match-guest-${entry.key}'),
                  isExpanded: true,
                  hint: const Text('Choose a guest'),
                  value: !_matches.containsKey(entry.key)
                      ? null
                      : entry.value.indexWhere(
                          (g) => g.id == _matches[entry.key],
                        ),
                  items: [
                    for (final (i, guest) in entry.value.indexed)
                      if (_matches[entry.key] == guest.id ||
                          !assigned.contains(guest.id))
                        DropdownMenuItem<int>(
                          value: i,
                          child: Text(
                            _withCompanions(
                              'List position ${positions[guest.id]}',
                              guest,
                            ),
                          ),
                        ),
                    const DropdownMenuItem<int>(
                      value: -1,
                      child: Text('Add a new guest'),
                    ),
                  ],
                  onChanged: (choice) {
                    if (choice == null) return;
                    setState(
                      () => _matches[entry.key] = choice == -1
                          ? null
                          : entry.value[choice].id,
                    );
                  },
                ),
              ],
            ],
            if (preview.isResolved) ...[
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: InkColors.pale,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'After import · ${_people(bride + groom)}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    Text('Bride · $bride    Groom · $groom'),
                    Text('Likely to come · $likely'),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: preview.isResolved ? _accept : null,
          child: Text(_replace ? 'Continue' : 'Import guests'),
        ),
      ],
    );
  }
}
