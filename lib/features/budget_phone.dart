part of 'budget_page.dart';

String _guestCount(int count) => '$count ${count == 1 ? 'guest' : 'guests'}';

class _PhoneTotals extends StatelessWidget {
  const _PhoneTotals({
    required this.store,
    required this.option,
    required this.onEdit,
    required this.compact,
  });

  final PlannerStore store;
  final BudgetOption? option;
  final VoidCallback onEdit;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    const soft = Color(0xfff4e3e9);
    const blush = Color(0xfff1bdd1);
    final total = option?.total ?? 0.0;
    final remaining = store.remainingBudget(total);
    final guests = option?.guests ?? 0;
    final progress = store.budget > 0
        ? (total / store.budget).clamp(0.0, 1.0)
        : total > 0
        ? 1.0
        : 0.0;
    final balance = remaining < 0 ? 'Over budget' : 'Budget remaining';
    final target = store.money(store.budget);

    Widget metric(String label, String amount, {bool edit = false}) {
      final value = Column(
        crossAxisAlignment: edit
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(color: soft, fontSize: 12)),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  amount,
                  style: TextStyle(
                    color: !edit && remaining < 0 ? blush : Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (edit) ...[
                const SizedBox(width: 6),
                const Icon(Icons.edit_outlined, size: 15, color: soft),
              ],
            ],
          ),
        ],
      );
      if (!edit) return value;
      return Tooltip(
        message: 'Edit budget target',
        child: InkWell(
          onTap: onEdit,
          borderRadius: BorderRadius.circular(8),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Align(
              widthFactor: 1,
              alignment: Alignment.centerRight,
              child: value,
            ),
          ),
        ),
      );
    }

    return Material(
      color: Colors.transparent,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(17, 3, 17, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 4,
              children: [
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    'PROJECTED TOTAL',
                    style: TextStyle(
                      color: soft,
                      fontSize: 11,
                      letterSpacing: 1.3,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Tooltip(
                  message: 'Change currency',
                  child: TextButton.icon(
                    onPressed: () => showCurrencyPicker(context, store),
                    iconAlignment: IconAlignment.end,
                    icon: const Icon(Icons.expand_more_rounded, size: 18),
                    label: Text(
                      compact
                          ? store.displayCurrencyCode
                          : 'Currency · ${store.displayCurrencyCode}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(0, 30),
                      foregroundColor: Colors.white,
                      backgroundColor: const Color(0x20ffffff),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                    ),
                  ),
                ),
              ],
            ),
            FittedBox(
              alignment: Alignment.centerLeft,
              fit: BoxFit.scaleDown,
              child: Text(
                store.money(total),
                style: titleStyle(37)
                    .copyWith(color: Colors.white, height: 1.05),
              ),
            ),
            if (option != null) ...[
              const SizedBox(height: 5),
              Text(
                [
                  '${option!.name} · ${_guestCount(guests)}',
                  if (guests > 0) '${store.money(total / guests)}/guest',
                ].join(compact ? '\n' : ' · '),
                style: const TextStyle(color: soft, fontSize: 13),
              ),
            ],
            const SizedBox(height: 13),
            LinearProgressIndicator(
              value: progress,
              minHeight: 6,
              borderRadius: BorderRadius.circular(6),
              backgroundColor: Colors.white24,
              color: blush,
              semanticsLabel: 'Budget used',
            ),
            const SizedBox(height: 7),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 6,
              children: [
                metric(balance, store.money(remaining.abs())),
                metric('Budget target', target, edit: true),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Unlike a fixed-height PageView, this strip grows with the venue names,
/// currency amounts and the user's text scale. Browsing never switches plans.
class _OptionStrip extends StatefulWidget {
  const _OptionStrip({
    required this.width,
    required this.options,
    required this.selected,
    required this.onSelect,
    required this.cards,
  });

  final double width;
  final List<BudgetOption> options;
  final String selected;
  final ValueChanged<String> onSelect;
  final Widget Function(double width, ValueChanged<String> onMoved) cards;

  @override
  State<_OptionStrip> createState() => _OptionStripState();
}

class _OptionStripState extends State<_OptionStrip> {
  final _scroll = ScrollController(keepScrollOffset: false);
  String? _movedId;

  double get _cardWidth => widget.options.length == 1
      ? widget.width
      : (widget.width * .79).clamp(0.0, 300.0);

  @override
  void initState() {
    super.initState();
    _reveal(animate: false);
  }

  @override
  void didUpdateWidget(_OptionStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    final moved = _movedId;
    _movedId = null;
    if (widget.selected != oldWidget.selected ||
        widget.width != oldWidget.width) {
      _reveal(animate: widget.width == oldWidget.width);
    } else if (moved != null) {
      _reveal(animate: true, id: moved);
    } else if (_scroll.hasClients &&
        !_scroll.position.isScrollingNotifier.value) {
      // Another editor may have changed the order while we're browsing.
      // Keep the visible card in place, even if it isn't the selected one.
      final index = (_scroll.offset / (_cardWidth + _optionGap)).round().clamp(
        0,
        oldWidget.options.length - 1,
      );
      final visible = oldWidget.options[index].id;
      if (index >= widget.options.length ||
          widget.options[index].id != visible) {
        _reveal(animate: false, id: visible);
      }
    }
  }

  void _reveal({required bool animate, String? id}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final index = widget.options.indexWhere(
        (v) => v.id == (id ?? widget.selected),
      );
      if (index < 0) return;
      final target = (index * (_cardWidth + _optionGap)).clamp(
        0.0,
        _scroll.position.maxScrollExtent,
      );
      if (!animate || MediaQuery.disableAnimationsOf(context)) {
        _scroll.jumpTo(target);
      } else {
        _scroll.animateTo(
          target,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final options = widget.options;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (options.length > 1)
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 6,
            children: [
              Text('Compare options', style: titleStyle(22)),
              PopupMenuButton<String>(
                tooltip: 'Select an event option',
                initialValue: widget.selected,
                onSelected: (id) {
                  if (id == widget.selected) {
                    _reveal(animate: true);
                  } else {
                    widget.onSelect(id);
                  }
                },
                itemBuilder: (_) => [
                  for (final option in options)
                    CheckedPopupMenuItem(
                      checked: option.id == widget.selected,
                      value: option.id,
                      child: Text(option.name),
                    ),
                ],
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          '${options.length} options',
                          style: const TextStyle(
                            color: InkColors.plum,
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                      ),
                      const Icon(
                        Icons.expand_more_rounded,
                        size: 19,
                        color: InkColors.plum,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          )
        else
          const SizedBox(height: 8),
        SingleChildScrollView(
          controller: _scroll,
          scrollDirection: Axis.horizontal,
          physics: _CardPhysics(_cardWidth + _optionGap),
          child: widget.cards(_cardWidth, (id) => _movedId = id),
        ),
      ],
    );
  }
}

class _CardPhysics extends ScrollPhysics {
  const _CardPhysics(this.extent, {super.parent});

  final double extent;

  @override
  _CardPhysics applyTo(ScrollPhysics? ancestor) =>
      _CardPhysics(extent, parent: buildParent(ancestor));

  @override
  bool shouldUpdate(covariant _CardPhysics old) =>
      super.shouldUpdate(old) || old.extent != extent;

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    if (position.outOfRange || position.atEdge) {
      return super.createBallisticSimulation(position, velocity);
    }
    final tolerance = toleranceFor(position);
    final start = (position.pixels / extent).floor() * extent;
    final end = (start + extent).clamp(0.0, position.maxScrollExtent);
    final forward = velocity.abs() > tolerance.velocity
        ? velocity > 0
        : position.pixels > (start + end) / 2;
    final target = forward ? end : start;
    if ((target - position.pixels).abs() < tolerance.distance) return null;
    return ScrollSpringSimulation(
      spring,
      position.pixels,
      target,
      velocity,
      tolerance: tolerance,
    );
  }
}

class _BudgetAction {
  const _BudgetAction(
    this.value,
    this.label, {
    this.icon,
    this.enabled = true,
    this.destructive = false,
  });
  final String value, label;
  final IconData? icon;
  final bool enabled, destructive;
}

class _BudgetMenu extends StatelessWidget {
  const _BudgetMenu({
    required this.name,
    required this.actions,
    required this.onSelected,
  });

  final String name;
  final List<_BudgetAction> actions;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final tooltip = 'Manage $name';
    if (isAppleMobile(context) && usePhoneLayout(context)) {
      return IconButton(
        tooltip: tooltip,
        icon: const Icon(
          cupertino.CupertinoIcons.ellipsis_circle,
          color: InkColors.plum,
        ),
        onPressed: () async {
          final result = await cupertino.showCupertinoModalPopup<String>(
            context: context,
            builder: (sheet) => cupertino.CupertinoActionSheet(
              title: Text(name),
              actions: [
                for (final action in actions)
                  if (action.enabled)
                    cupertino.CupertinoActionSheetAction(
                      isDestructiveAction: action.destructive,
                      onPressed: () => Navigator.pop(sheet, action.value),
                      child: Text(action.label),
                    ),
              ],
              cancelButton: cupertino.CupertinoActionSheetAction(
                onPressed: () => Navigator.pop(sheet),
                child: const Text('Cancel'),
              ),
            ),
          );
          if (result != null && context.mounted) onSelected(result);
        },
      );
    }
    return PopupMenuButton<String>(
      tooltip: tooltip,
      onSelected: onSelected,
      icon: Icon(
        usePhoneLayout(context) ? Icons.more_vert : Icons.more_horiz,
        size: 20,
      ),
      itemBuilder: (_) => [
        for (final action in actions) ...[
          if (action.value == 'delete' || action.value == 'photo')
            const PopupMenuDivider(),
          PopupMenuItem(
            value: action.value,
            enabled: action.enabled,
            child: action.icon == null
                ? Text(action.label)
                : Row(
                    children: [
                      Icon(
                        action.icon,
                        size: 18,
                        color: !action.enabled
                            ? Theme.of(context).disabledColor
                            : action.destructive
                            ? Theme.of(context).colorScheme.error
                            : InkColors.plum,
                      ),
                      const SizedBox(width: 12),
                      Flexible(child: Text(action.label)),
                    ],
                  ),
          ),
        ],
      ],
    );
  }
}
