part of 'budget_page.dart';

Future<CostItem?> showCostChoicesDialog(
  BuildContext context,
  PlannerStore store,
  CostItem item,
  int guests,
) => showDialog<CostItem>(
  context: context,
  builder: (_) => _CostChoicesDialog(store: store, item: item, guests: guests),
);

class _CostChoicesDialog extends StatefulWidget {
  const _CostChoicesDialog({
    required this.store,
    required this.item,
    required this.guests,
  });
  final PlannerStore store;
  final CostItem item;
  final int guests;

  @override
  State<_CostChoicesDialog> createState() => _CostChoicesDialogState();
}

class _CostChoicesDialogState extends State<_CostChoicesDialog> {
  late final List<CostChoice> _choices;
  late String _selected;
  late final CostChoice _original;

  @override
  void initState() {
    super.initState();
    final item = widget.item;
    _choices = item.choices.isEmpty
        ? [
            CostChoice(
              id: newId(),
              name: 'Original quote',
              amount: item.amount,
              perGuest: item.perGuest,
              isExample: item.isExample,
            ),
          ]
        : [...item.choices];
    _original = _choices.first;
    _selected = item.selectedChoiceId ?? _original.id;
  }

  Future<void> _edit([CostChoice? old]) async {
    final updated = await showDialog<CostChoice>(
      context: context,
      builder: (_) => _QuoteEditor(
        original: old,
        entry: _MoneyEntry(widget.store, old?.amount),
        initialPerGuest:
            old?.perGuest ??
            _choices.firstWhere((q) => q.id == _selected).perGuest,
      ),
    );
    if (updated == null || !mounted) return;
    setState(() {
      if (old == null) {
        _choices.add(updated);
      } else {
        _choices[_choices.indexWhere((q) => q.id == old.id)] = updated;
      }
    });
  }

  Future<void> _remove(CostChoice quote) async {
    if (_choices.length == 1) return;
    final fallback = _choices.firstWhere((q) => q.id != quote.id);
    final isSelected = quote.id == _selected;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('Remove quote?'),
        content: Text(
          isSelected
              ? 'Remove “${quote.name}” from the list? “${fallback.name}” will be selected in its place. Changes apply when you save the options.'
              : 'Remove “${quote.name}” from the list? Changes apply when you save the options.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove quote'),
          ),
        ],
      ),
    );
    if (accepted != true || !mounted) return;
    setState(() {
      _choices.removeWhere((q) => q.id == quote.id);
      if (isSelected) _selected = fallback.id;
    });
  }

  void _save() {
    final item = widget.item;
    // Opening the manager or trying a second quote and removing it again
    // does not change a classic item's save format.
    if (item.choices.isEmpty &&
            _choices.length == 1 &&
            identical(_choices.single, _original) ||
        item.choices.isNotEmpty &&
            item.selectedChoiceId == _selected &&
            item.choices.length == _choices.length &&
            Iterable<int>.generate(_choices.length)
                .every((i) => identical(_choices[i], item.choices[i]))) {
      Navigator.pop(context, item);
      return;
    }
    Navigator.pop(context, item.withChoices(_choices, _selected));
  }

  Widget _row(CostChoice quote) {
    final active = _selected == quote.id;
    final money = widget.store.money;
    final basis = quote.perGuest
        ? '${money(quote.amount)} × ${widget.guests} ${widget.guests == 1 ? 'guest' : 'guests'}'
        : 'Fixed cost';
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Material(
        color: active ? InkColors.pale : InkColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: active ? InkColors.rose : InkColors.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: Row(
          children: [
            Expanded(
              child: RadioListTile<String>(
                key: ValueKey('pick-quote-${quote.id}'),
                value: quote.id,
                selected: active,
                contentPadding: const EdgeInsets.fromLTRB(6, 4, 0, 4),
                horizontalTitleGap: 5,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(
                  quote.name,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: InkColors.ink,
                  ),
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${money(quote.totalFor(widget.guests))} total',
                      style: const TextStyle(
                        color: InkColors.plum,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      quote.isExample ? '$basis · Example price' : basis,
                      style: const TextStyle(
                        color: InkColors.muted,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            PopupMenuButton<String>(
              tooltip: 'Manage ${quote.name}',
              icon: const Icon(Icons.more_horiz, color: InkColors.muted),
              onSelected: (action) {
                if (action == 'edit') {
                  _edit(quote);
                } else {
                  _remove(quote);
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'edit', child: Text('Edit quote')),
                PopupMenuItem(
                  value: 'remove',
                  enabled: _choices.length > 1,
                  child: const Text('Remove quote'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
    title: Text('Quote options', style: titleStyle(27)),
    content: SizedBox(
      width: 445,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            widget.item.name,
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              color: InkColors.ink,
            ),
          ),
          const SizedBox(height: 3),
          const Text(
            'Only the selected quote counts toward your budget.',
            style: TextStyle(color: InkColors.muted),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton.icon(
              onPressed: () => _edit(),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Add quote'),
            ),
          ),
          RadioGroup<String>(
            groupValue: _selected,
            onChanged: (value) {
              if (value != null) setState(() => _selected = value);
            },
            child: Column(children: [for (final q in _choices) _row(q)]),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: _save, child: const Text('Save options')),
    ],
  );
}

class _QuoteEditor extends StatefulWidget {
  const _QuoteEditor({
    required this.original,
    required this.entry,
    required this.initialPerGuest,
  });
  final CostChoice? original;
  final _MoneyEntry entry;
  final bool initialPerGuest;
  @override
  State<_QuoteEditor> createState() => _QuoteEditorState();
}

class _QuoteEditorState extends State<_QuoteEditor> {
  late final _name = TextEditingController(text: widget.original?.name ?? '');
  late final _amount = TextEditingController(text: widget.entry.initial);
  late bool _perGuest = widget.initialPerGuest;
  String? _nameError, _amountError;

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    final result = widget.entry.read(_amount.text);
    setState(() {
      _nameError = name.isEmpty ? 'Enter a name for this quote.' : null;
      _amountError = result.error;
    });
    if (name.isEmpty || result.amount == null) return;
    final old = widget.original;
    final samePrice =
        old != null && old.amount == result.amount && old.perGuest == _perGuest;
    final updated = samePrice && old.name == name
        ? old
        : CostChoice(
            id: old?.id ?? newId(),
            name: name,
            amount: result.amount!,
            perGuest: _perGuest,
            isExample: samePrice && old.isExample,
          );
    Navigator.pop(context, updated);
  }

  @override
  Widget build(BuildContext context) => _EditorFrame(
    title: widget.original == null ? 'New quote' : 'Edit quote',
    submit: widget.original == null ? 'Add to list' : 'Apply changes',
    onSave: _submit,
    children: [
      PlannerTextField(
        controller: _name,
        autofocus: true,
        textInputAction: TextInputAction.next,
        decoration: InputDecoration(
          labelText: 'Quote name',
          hintText: 'e.g. Family-style dinner',
          errorText: _nameError,
        ),
      ),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('Fixed cost')),
            ButtonSegment(value: true, label: Text('Per guest')),
          ],
          selected: {_perGuest},
          onSelectionChanged: (selection) =>
              setState(() => _perGuest = selection.single),
        ),
      ),
      TextField(
        controller: _amount,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        onSubmitted: (_) => _submit(),
        decoration: InputDecoration(
          labelText: _perGuest ? 'Price per guest' : 'Fixed amount',
          prefixText: '${widget.entry.currency}  ',
          hintText: '0',
          helperText: widget.entry.helper,
          helperMaxLines: 3,
          errorText: _amountError,
          errorMaxLines: 2,
        ),
      ),
    ],
  );
}
