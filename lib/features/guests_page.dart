import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart' as ios;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../design.dart';
import '../guest_csv.dart';
import '../mobile.dart';
import '../planner.dart';

String _side(GuestSide side) => side == GuestSide.bride ? 'Bride' : 'Groom';
String _people(int n) => '$n ${n == 1 ? 'guest' : 'guests'}';
const _starInk = Color(0xff765019);
const _starTint = Color(0xfffbf1dd);
typedef _ImportDecision = ({bool replace, Map<int, String?> matches});

enum _CsvAction {
  load('Import CSV', Icons.file_upload_outlined),
  save('Export CSV', Icons.file_download_outlined),
  help('CSV format', Icons.info_outline_rounded);

  const _CsvAction(this.label, this.icon);
  final String label;
  final IconData icon;
}

enum _SideFilter {
  both(null),
  bride(GuestSide.bride),
  groom(GuestSide.groom);

  const _SideFilter(this.side);
  final GuestSide? side;
}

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
  _SideFilter _filter = _SideFilter.both;
  bool _likelyOnly = false;
  bool _working = false;

  @override
  void dispose() {
    _keyboardGuestFocus.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _edit(GuestSide side, [WeddingGuest? guest]) async {
    final savedSide = await showPlannerEditor<GuestSide>(
      context: context,
      barrierDismissible: !usePhoneLayout(context),
      builder: (_) => _GuestEditor(
        store: widget.store,
        side: side,
        guest: guest,
        initiallyStarred: _likelyOnly,
      ),
    );
    if (!mounted || savedSide == null) return;
    if (usePhoneLayout(context) && _filter.side != null && savedSide != side) {
      setState(() {
        _filter = _SideFilter.values.firstWhere((f) => f.side == savedSide);
      });
    }
    if (_query.isNotEmpty) _clearSearch();
  }

  void _clearSearch() {
    _search.clear();
    setState(() => _query = '');
  }

  void _selectGuestView({required bool likelyOnly}) {
    if (_likelyOnly != likelyOnly) setState(() => _likelyOnly = likelyOnly);
  }

  void _chooseCsvAction(_CsvAction action) {
    switch (action) {
      case _CsvAction.load:
        _fileAction(true);
      case _CsvAction.save:
        _fileAction(false);
      case _CsvAction.help:
        _formatHelp();
    }
  }

  Future<void> _showFileSheet() async {
    FocusScope.of(context).unfocus();
    final action = await ios.showCupertinoModalPopup<_CsvAction>(
      context: context,
      builder: (sheetContext) => ios.CupertinoActionSheet(
        title: const Text('Guest list'),
        actions: [
          for (final action in _CsvAction.values)
            ios.CupertinoActionSheetAction(
              onPressed: () => Navigator.pop(sheetContext, action),
              child: Text(action.label),
            ),
        ],
        cancelButton: ios.CupertinoActionSheetAction(
          isDefaultAction: true,
          onPressed: () => Navigator.pop(sheetContext),
          child: const Text('Cancel'),
        ),
      ),
    );
    if (mounted && action != null) _chooseCsvAction(action);
  }

  Widget _fileMenu() {
    const tooltip = 'Guest list options';
    if (_working) {
      return const Padding(
        padding: EdgeInsets.all(14),
        child: SizedBox.square(
          dimension: 20,
          child: CircularProgressIndicator.adaptive(strokeWidth: 2),
        ),
      );
    }
    if (isAppleMobile(context)) {
      return IconButton(
        tooltip: tooltip,
        onPressed: _showFileSheet,
        icon: const Icon(Icons.more_horiz_rounded),
      );
    }
    return PopupMenuButton<_CsvAction>(
      tooltip: tooltip,
      icon: const Icon(Icons.more_vert_rounded),
      onOpened: () => FocusScope.of(context).unfocus(),
      onSelected: _chooseCsvAction,
      itemBuilder: (_) => [
        for (final action in _CsvAction.values)
          PopupMenuItem(
            value: action,
            child: Row(
              children: [
                Icon(action.icon, size: 20),
                const SizedBox(width: 12),
                Flexible(child: Text(action.label)),
              ],
            ),
          ),
      ],
    );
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
        final decision = await showPlannerEditor<_ImportDecision>(
          context: context,
          barrierDismissible: !usePhoneLayout(context),
          builder: (_) =>
              _ImportPreview(store: widget.store, incoming: incoming),
        );
        if (!mounted || decision == null) return;
        widget.store.importGuests(
          incoming,
          replace: decision.replace,
          matches: decision.matches,
        );
        if (usePhoneLayout(context)) {
          _filter = _SideFilter.both;
          _likelyOnly = false;
        }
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
      setState(() => _working = false);
      final details = error is FormatException
          ? error.message
          : error.toString();
      await _showCsvInfo(
        importing
            ? 'Couldn’t import this CSV'
            : 'Couldn’t export the guest list',
        Text(importing ? '$details\n\nYour guest list is unchanged.' : details),
      );
    } finally {
      if (mounted && _working) setState(() => _working = false);
    }
  }

  Future<void> _showCsvInfo(String title, Widget content) {
    if (isAppleMobile(context)) {
      return ios.showCupertinoDialog<void>(
        context: context,
        builder: (context) => ios.CupertinoAlertDialog(
          title: Text(title),
          content: content,
          actions: [
            ios.CupertinoDialogAction(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    }
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(title),
        content: content,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _formatHelp() => _showCsvInfo(
    'Guest CSV format',
    const SizedBox(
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
  );

  Widget _header({
    required bool wide,
    required bool emptyPlan,
    required bool stackTotals,
  }) {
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
    if (usePhoneLayout(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MobilePageHeading(
            title: 'Guests',
            action: 'Add guest',
            onPressed: () => _edit(_filter.side ?? GuestSide.bride),
            secondary: _fileMenu(),
          ),
          const SizedBox(height: 14),
          if (emptyPlan)
            _GuestIntro(onImport: _working ? null : () => _fileAction(true))
          else ...[
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: summary.first),
                  const SizedBox(width: 8),
                  Expanded(child: summary.last),
                ],
              ),
            ),
            const SizedBox(height: 14),
            MobileSearchField(
              controller: _search,
              hint: 'Search guest names',
              onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
              onClear: _clearSearch,
            ),
            const SizedBox(height: 12),
            MobileSegments<_SideFilter>(
              items: {
                for (final filter in _SideFilter.values)
                  filter: filter.side == null
                      ? 'Both lists'
                      : _side(filter.side!),
              },
              value: _filter,
              onChanged: (filter) => setState(() => _filter = filter),
            ),
            const SizedBox(height: 12),
          ],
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
          _edit(wide ? GuestSide.bride : _filter.side ?? GuestSide.bride),
      label: const Text('Add guest'),
    );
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
    return Column(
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
        if (stackTotals)
          ...summary.map(
            (card) =>
                Padding(padding: const EdgeInsets.only(bottom: 6), child: card),
          )
        else
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final card in summary) ...[
                if (card != summary.first) SizedBox(width: wide ? 12 : 6),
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
              for (final filter in _SideFilter.values)
                ChoiceChip(
                  label: Text(
                    filter.side == null ? 'Both lists' : _side(filter.side!),
                  ),
                  selected: _filter == filter,
                  onSelected: (_) => setState(() => _filter = filter),
                ),
            ],
          ),
          const SizedBox(height: 12),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.store,
    builder: (context, _) => LayoutBuilder(
      builder: (context, constraints) {
        final phone = usePhoneLayout(context);
        final emptyPlan = phone && widget.store.guests.isEmpty;
        final outer = constraints.maxWidth;
        final inset = phone
            ? 18.0
            : math.max(
                outer >= 850
                    ? 36.0
                    : outer >= 500
                    ? 26.0
                    : 18.0,
                (outer - 1340) / 2,
              );
        final width = outer - 2 * inset;
        final tallText = MediaQuery.textScalerOf(context).scale(16) > 22;
        final wide = !phone && width >= 650 && !tallText;
        final searchBoth =
            phone && _filter == _SideFilter.both && _query.isNotEmpty;
        final lists = <GuestSide, ({int total, List<WeddingGuest> rows})>{};
        for (final side in GuestSide.values) {
          if (!wide && _filter.side != null && _filter.side != side) continue;
          final all = widget.store.orderedGuests(side);
          final guests = _likelyOnly
              ? all.where((g) => g.starred).toList()
              : all;
          final rows = _query.isEmpty
              ? guests
              : guests
                    .where((g) => g.name.toLowerCase().contains(_query))
                    .toList();
          // Show matches first, without an empty panel for the other side.
          if (searchBoth && rows.isEmpty) continue;
          lists[side] = (
            total: guests.fold<int>(0, (n, g) => n + g.headcount),
            rows: rows,
          );
        }

        Widget sideList(GuestSide side) {
          final list = lists[side]!.rows;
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
                  headcount: lists[side]!.total,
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

        return CustomScrollView(
          keyboardDismissBehavior: phone
              ? ScrollViewKeyboardDismissBehavior.onDrag
              : ScrollViewKeyboardDismissBehavior.manual,
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(inset, phone ? 12 : 28, inset, 40),
              sliver: SliverMainAxisGroup(
                slivers: [
                  SliverToBoxAdapter(
                    child: _header(
                      wide: wide,
                      emptyPlan: emptyPlan,
                      stackTotals: tallText || width < 310,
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
                  else if (lists.isEmpty && !emptyPlan)
                    SliverToBoxAdapter(
                      child: _EmptyList(
                        searching: true,
                        likelyOnly: _likelyOnly,
                        onClear: _clearSearch,
                        onAdd: () => _edit(GuestSide.bride),
                      ),
                    )
                  else if (!emptyPlan)
                    for (final side in lists.keys) ...[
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

class _GuestIntro extends StatelessWidget {
  const _GuestIntro({required this.onImport});
  final VoidCallback? onImport;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
    decoration: BoxDecoration(
      color: InkColors.surface,
      border: Border.all(color: InkColors.line),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      children: [
        const CircleAvatar(
          radius: 24,
          backgroundColor: InkColors.pale,
          child: Icon(Icons.people_outline_rounded, color: InkColors.plum),
        ),
        const SizedBox(height: 16),
        Text(
          'Who’s coming?',
          style: titleStyle(26),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        const Text(
          'Add guests and their companions, then star the people likely to come. Already have a spreadsheet?',
          textAlign: TextAlign.center,
          style: TextStyle(color: InkColors.muted, height: 1.5),
        ),
        const SizedBox(height: 14),
        OutlinedButton(onPressed: onImport, child: const Text('Import CSV')),
      ],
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
    final phone = usePhoneLayout(context);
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
            padding: EdgeInsets.symmetric(
              horizontal: 12,
              vertical: phone ? 9 : 14,
            ),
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
                            style: titleStyle(phone ? 25 : 31)
                                .copyWith(color: foreground),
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
                    Text(
                      '${_side(side)}’s list',
                      style: titleStyle(usePhoneLayout(context) ? 21 : 26),
                    ),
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
  Widget build(BuildContext context) {
    final phone = usePhoneLayout(context);
    final grip = reorderIndex == null ? 0.0 : _gripWidth;
    final name = Text(
      guest.name,
      style: TextStyle(
        fontWeight: FontWeight.w600,
        fontSize: phone ? 16 : null,
      ),
    );
    final companions = Text(
      '+${guest.additionalGuests}',
      style: TextStyle(
        color: InkColors.plum,
        fontSize: phone ? 14 : 13,
        fontWeight: FontWeight.w600,
      ),
    );
    return Padding(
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
                left: phone ? 48 : grip + 48,
                right: phone ? grip : 0,
              ),
              child: Semantics(
                container: true,
                button: true,
                excludeSemantics: true,
                label: _editLabel,
                hint: !phone && reorderIndex != null
                    ? 'Use Alt and the up or down arrow to reorder with a keyboard.'
                    : null,
                onTap: onEdit,
                child: InkWell(
                  focusNode: focusNode,
                  mouseCursor: SystemMouseCursors.click,
                  onTap: onEdit,
                  child: Container(
                    constraints: BoxConstraints(minHeight: phone ? 56 : 48),
                    alignment: phone ? Alignment.centerLeft : null,
                    padding: const EdgeInsets.fromLTRB(2, 12, 13, 12),
                    child: phone
                        ? OverflowBar(
                            alignment: MainAxisAlignment.spaceBetween,
                            spacing: 8,
                            children: [
                              name,
                              if (guest.additionalGuests > 0) companions,
                            ],
                          )
                        : Row(
                            children: [
                              Expanded(child: name),
                              if (guest.additionalGuests > 0) ...[
                                const SizedBox(width: 8),
                                companions,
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
              left: phone ? 0 : grip,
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
                    tooltip:
                        '${guest.starred ? 'Unstar' : 'Star'} ${guest.name}',
                    onPressed: onToggleStar,
                    icon: Icon(
                      guest.starred
                          ? Icons.star_rounded
                          : Icons.star_border_rounded,
                      size: phone ? 24 : 21,
                      color: guest.starred ? _starInk : InkColors.muted,
                    ),
                  ),
                ),
              ),
            ),
            if (reorderIndex case final index?)
              Positioned(
                left: phone ? null : 0,
                right: phone ? 0 : null,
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
                          decoration: phone
                              ? const BoxDecoration()
                              : BoxDecoration(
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
  final _nameFocus = FocusNode();
  final _extrasFocus = FocusNode();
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
    _nameFocus.dispose();
    _extras.dispose();
    _extrasFocus.dispose();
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
      if (usePhoneLayout(context)) {
        (name.isEmpty ? _nameFocus : _extrasFocus).requestFocus();
      }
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
    Navigator.pop(context, _guestSide);
  }

  Future<void> _remove() async {
    final guest = widget.guest!;
    final remove = await confirmPlannerAction(
      context,
      title: 'Remove this guest?',
      message: guest.additionalGuests == 0
          ? 'Remove ${guest.name} from the guest list?'
          : 'Remove ${guest.name} and ${guest.additionalGuests} ${guest.additionalGuests == 1 ? 'companion' : 'companions'} from the guest list?',
      confirm: 'Remove guest',
      cancel: 'Keep guest',
    );
    if (remove && mounted) {
      widget.store.removeGuest(guest.id);
      Navigator.pop(context, guest.side);
    }
  }

  @override
  Widget build(BuildContext context) {
    final phone = usePhoneLayout(context);
    return PlannerEditor(
      title: widget.guest == null ? 'New guest' : 'Edit guest',
      width: 420,
      titleSize: 26,
      onSubmit: _save,
      submit: 'Save guest',
      destructive: widget.guest == null
          ? null
          : TextButton(
              onPressed: _remove,
              style: TextButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.error,
              ),
              child: const Text('Remove'),
            ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PlannerTextField(
            controller: _name,
            focusNode: _nameFocus,
            autofocus: !phone || widget.guest == null,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            onSubmitted: phone ? (_) => _extrasFocus.requestFocus() : null,
            decoration: InputDecoration(
              labelText: 'Guest name',
              errorText: _nameError,
            ),
            onChanged: (_) {
              if (_nameError != null) setState(() => _nameError = null);
            },
          ),
          const SizedBox(height: 16),
          if (phone)
            MobileSegments<GuestSide>(
              items: {for (final side in GuestSide.values) side: _side(side)},
              value: _guestSide,
              onChanged: (side) => setState(() => _guestSide = side),
            )
          else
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
            focusNode: _extrasFocus,
            selectAllOnFocus: phone ? true : null,
            textInputAction: TextInputAction.done,
            keyboardType: TextInputType.number,
            textAlign: TextAlign.center,
            decoration: InputDecoration(
              labelText: 'Additional guests',
              errorText: _countError,
              errorMaxLines: 4,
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
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            inactiveThumbColor: phone && !isAppleMobile(context)
                ? InkColors.muted
                : null,
            title: const Text('Star this guest'),
            subtitle: const Text(
              'Include this guest and their companions in Likely to come.',
            ),
            value: _starred,
            onChanged: (value) => setState(() => _starred = value),
          ),
        ],
      ),
    );
  }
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
    final replace = await confirmPlannerAction(
      context,
      title: 'Replace the entire guest list?',
      message:
          'Your current list includes ${_people(widget.store.totalGuestCount)}. Replacing it with this file will give you a total of ${_people(_fileHeadcount)}.',
      confirm: 'Replace guest list',
      cancel: 'Go back',
    );
    if (mounted && replace) _finish();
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
    return PlannerEditor(
      title: 'Review CSV import',
      titleSize: 26,
      width: 450,
      onSubmit: preview.isResolved ? _accept : null,
      submit: _replace ? 'Continue' : 'Import guests',
      content: Column(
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
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            inactiveThumbColor:
                usePhoneLayout(context) && !isAppleMobile(context)
                ? InkColors.muted
                : null,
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
                itemHeight: null,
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
    );
  }
}
