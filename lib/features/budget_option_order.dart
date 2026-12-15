part of 'budget_page.dart';

const _optionGap = 12.0;

/// The desktop grid wraps and the phone strip grows with text size. Use the
/// actual card bounds for both, including while the viewport scrolls under a
/// stationary pointer. Only commit a move when the grip is dropped.
class _OptionCards extends StatefulWidget {
  const _OptionCards({
    required this.store,
    required this.options,
    required this.cardWidth,
    required this.columns,
    required this.changingPhotos,
    required this.onMenu,
    this.onMoved,
  });

  final PlannerStore store;
  final List<BudgetOption> options;
  final double cardWidth;
  final int columns;
  final Set<String> changingPhotos;
  final void Function(BudgetOption, String) onMenu;
  final ValueChanged<String>? onMoved;

  @override
  State<_OptionCards> createState() => _OptionCardsState();
}

class _OptionCardsState extends State<_OptionCards> {
  final _cards = <String, GlobalKey>{};
  String? _dragging, _target;
  late Offset _pointer;
  OverlayEntry? _preview;
  EdgeDraggingAutoScroller? _scroller;

  @override
  void didUpdateWidget(_OptionCards oldWidget) {
    super.didUpdateWidget(oldWidget);
    final ids = widget.options.map((option) => option.id).toSet();
    _cards.removeWhere((id, _) => !ids.contains(id));
    if (_dragging != null && (!ids.contains(_dragging) || ids.length < 2)) {
      _clearDrag();
    }
  }

  @override
  void dispose() {
    _clearDrag();
    super.dispose();
  }

  void _clearDrag() {
    _scroller?.stopAutoScroll();
    _scroller = null;
    _preview?.remove();
    _preview?.dispose();
    _preview = null;
    _dragging = _target = null;
  }

  int _index(String? id) => widget.options.indexWhere((v) => v.id == id);

  void _move(String id, String anchor) {
    if (!mounted) return;
    final after = _index(id) < _index(anchor);
    if (!widget.store.reorderOption(id, relativeToId: anchor, after: after)) {
      return;
    }
    if (widget.onMoved case final reveal?) {
      reveal(id);
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final card = _cards[id]?.currentContext;
      if (!mounted || card == null) return;
      Scrollable.ensureVisible(
        card,
        alignmentPolicy: after
            ? ScrollPositionAlignmentPolicy.keepVisibleAtEnd
            : ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      );
    });
  }

  void _step(String id, int delta) {
    if (!mounted) return;
    final from = _index(id);
    final to = from + delta;
    if (from < 0 || to < 0 || to >= widget.options.length) return;
    _move(id, widget.options[to].id);
  }

  Drag? _start(BudgetOption option, Offset position) {
    if (_dragging != null) return null;
    _pointer = position;
    setState(() => _dragging = option.id);
    _scroller = EdgeDraggingAutoScroller(
      Scrollable.of(context),
      velocityScalar: 24,
      onScrollViewScrolled: _updateTarget,
    );
    _preview = OverlayEntry(builder: (ctx) => _label(ctx, option.name));
    Overlay.of(context).insert(_preview!);
    return _OptionDrag(
      updateBy: (delta) {
        _pointer += delta;
        _preview?.markNeedsBuild();
        _updateTarget();
      },
      finish: (dropped) {
        if (_dragging != option.id) return;
        final target = _target;
        setState(_clearDrag);
        if (dropped && target != null) _move(option.id, target);
      },
    );
  }

  Widget _label(BuildContext context, String name) {
    final size = MediaQuery.sizeOf(context);
    final above = _pointer.dy > 80;
    return Positioned(
      left: 8,
      right: 8,
      top: above ? null : _pointer.dy + 12,
      bottom: above ? size.height - _pointer.dy + 12 : null,
      child: IgnorePointer(
        child: Align(
          alignment: Alignment(
            (2 * _pointer.dx / size.width - 1).clamp(-1, 1),
            0,
          ),
          child: Container(
            constraints: const BoxConstraints(maxWidth: 220),
            decoration: BoxDecoration(
              color: InkColors.plum,
              borderRadius: BorderRadius.circular(10),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                inherit: false,
                fontFamily: 'DM Sans',
                color: Colors.white,
                fontSize: 14,
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _updateTarget() {
    if (!mounted || _dragging == null) return;
    final viewport =
        _scroller!.scrollable.context.findRenderObject() as RenderBox;
    final area = viewport.localToGlobal(Offset.zero) & viewport.size;
    final deck = context.findRenderObject() as RenderBox;
    final region = deck.localToGlobal(Offset.zero) & deck.size;
    if (!region.inflate(24).contains(_pointer)) {
      _scroller?.stopAutoScroll();
      if (_target != null) setState(() => _target = null);
      return;
    }
    // At the very end of the strip the edge can be in the page padding.
    final point = Offset(_pointer.dx.clamp(area.left, area.right), _pointer.dy);
    String? target;
    for (final entry in _cards.entries) {
      final box = entry.value.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.attached) continue;
      final bounds = box.localToGlobal(Offset.zero) & box.size;
      if (bounds.inflate(_optionGap / 2).contains(point)) {
        if (entry.key != _dragging) target = entry.key;
        break;
      }
    }
    if (target != _target) setState(() => _target = target);
    _scroller?.startAutoScrollIfNecessary(
      Rect.fromCenter(
        center: _pointer,
        width: area.width.clamp(0, 88),
        height: area.height.clamp(0, 88),
      ).intersect(region),
    );
  }

  Widget _grip(BudgetOption option, int i) {
    final count = widget.options.length;
    return Semantics(
      container: true,
      identifier: 'budget-reorder-option-$i',
      label: 'Reorder ${option.name}',
      value: '${i + 1} of $count',
      hint: usePhoneLayout(context)
          ? null
          : 'Use Alt and the left or right arrow to reorder with a keyboard.',
      onDecrease: i > 0 ? () => _step(option.id, -1) : null,
      onIncrease: i < count - 1 ? () => _step(option.id, 1) : null,
      decreasedValue: i > 0 ? '$i of $count' : null,
      increasedValue: i < count - 1 ? '${i + 2} of $count' : null,
      child: Tooltip(
        message: 'Drag to reorder',
        triggerMode: TooltipTriggerMode.manual,
        excludeFromSemantics: true,
        child: MouseRegion(
          cursor: SystemMouseCursors.grab,
          child: RawGestureDetector(
            behavior: HitTestBehavior.opaque,
            gestures: {
              ImmediateMultiDragGestureRecognizer:
                  GestureRecognizerFactoryWithHandlers<
                    ImmediateMultiDragGestureRecognizer
                  >(
                    ImmediateMultiDragGestureRecognizer.new,
                    (recognizer) =>
                        recognizer.onStart = (p) => _start(option, p),
                  ),
            },
            child: Center(
              child: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: InkColors.surface,
                  border: Border.all(color: InkColors.line),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.drag_indicator_rounded,
                  color: InkColors.plum,
                  size: 20,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _card(int i, bool phone) {
    final option = widget.options[i];
    final id = option.id;
    final earlier = i > 0;
    final later = i < widget.options.length - 1;
    final horizontal = phone || widget.columns > 1;
    final after = _target == id && _index(_dragging) < i;
    return CallbackShortcuts(
      key: ValueKey(id),
      bindings: {
        if (earlier)
          const SingleActivator(LogicalKeyboardKey.arrowLeft, alt: true): () =>
              _step(id, -1),
        if (later)
          const SingleActivator(LogicalKeyboardKey.arrowRight, alt: true): () =>
              _step(id, 1),
        if (!phone && i >= widget.columns)
          const SingleActivator(LogicalKeyboardKey.arrowUp, alt: true): () =>
              _step(id, -widget.columns),
        if (!phone && i + widget.columns < widget.options.length)
          const SingleActivator(LogicalKeyboardKey.arrowDown, alt: true): () =>
              _step(id, widget.columns),
      },
      child: SizedBox(
        key: _cards.putIfAbsent(id, GlobalKey.new),
        width: widget.cardWidth,
        child: Stack(
          children: [
            Opacity(
              opacity: _dragging == id ? .48 : 1,
              child: _OptionCard(
                option: option,
                canMoveEarlier: earlier,
                canMoveLater: later,
                compact: widget.columns == 1,
                active: widget.store.selectedOptionId == id,
                total: widget.store.money(option.total),
                changingPhoto: widget.changingPhotos.contains(id),
                onSelect: () => widget.store.selectOption(id),
                onMenu: (action) {
                  if (action == 'earlier' || action == 'later') {
                    _step(id, action == 'earlier' ? -1 : 1);
                  } else if (mounted) {
                    widget.onMenu(option, action);
                  }
                },
              ),
            ),
            if (earlier || later)
              Positioned(
                right: 51,
                top: 2,
                width: 48,
                height: 48,
                child: _grip(option, i),
              ),
            if (_target == id)
              Positioned.fill(
                child: Align(
                  alignment: horizontal
                      ? (after ? Alignment.centerRight : Alignment.centerLeft)
                      : (after ? Alignment.bottomCenter : Alignment.topCenter),
                  child: Container(
                    width: horizontal ? 4 : null,
                    height: horizontal ? null : 4,
                    decoration: BoxDecoration(
                      color: InkColors.plum,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final phone = usePhoneLayout(context);
    final cards = [
      for (var i = 0; i < widget.options.length; i++) _card(i, phone),
    ];
    return phone
        ? Row(
            spacing: _optionGap,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: cards,
          )
        : Wrap(spacing: _optionGap, runSpacing: _optionGap, children: cards);
  }
}

class _OptionDrag extends Drag {
  _OptionDrag({required this.updateBy, required this.finish});

  final ValueChanged<Offset> updateBy;
  final ValueChanged<bool> finish;

  @override
  void update(DragUpdateDetails details) => updateBy(details.delta);
  @override
  void end(DragEndDetails details) => finish(true);
  @override
  void cancel() => finish(false);
}
