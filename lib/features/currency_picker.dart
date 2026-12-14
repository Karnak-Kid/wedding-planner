import 'package:material_ui/material_ui.dart';

import '../currencies.dart';
import '../design.dart';
import '../mobile.dart';
import '../planner.dart';

Future<void> showCurrencyPicker(BuildContext context, PlannerStore store) =>
    showPlannerEditor<void>(
      context: context,
      barrierDismissible: true,
      builder: (_) => _CurrencyPicker(store: store),
    );

String _rateText(double rate) {
  if (rate == rate.roundToDouble() && rate.abs() < 1e12) {
    return rate.toStringAsFixed(0);
  }
  final text = rate.toStringAsPrecision(7);
  return text.contains('e') || !text.contains('.')
      ? text
      : text.replaceFirst(RegExp(r'\.?0+$'), '');
}

class _CurrencyPicker extends StatefulWidget {
  const _CurrencyPicker({required this.store});
  final PlannerStore store;

  @override
  State<_CurrencyPicker> createState() => _CurrencyPickerState();
}

class _CurrencyPickerState extends State<_CurrencyPicker> {
  final _query = TextEditingController();
  final _rows = ScrollController();
  // Preserve the search field's input connection when the keyboard moves the
  // header from the fixed area into the scrollable list.
  final _headerKey = GlobalKey();

  PlannerStore get store => widget.store;

  @override
  void dispose() {
    _rows.dispose();
    _query.dispose();
    super.dispose();
  }

  void _search(String query) {
    setState(() {});
    if (_rows.hasClients) _rows.jumpTo(0);
  }

  void _clear() {
    _query.clear();
    _search('');
  }

  Future<void> _editRate(String code) async {
    final applied = await showPlannerEditor<bool>(
      context: context,
      barrierDismissible: true,
      builder: (_) => _RateDialog(store: store, code: code),
    );
    if (applied == true && mounted) Navigator.pop(context);
  }

  void _choose(String code) {
    if (store.rateFor(code) == null) {
      _editRate(code);
      return;
    }
    store.selectDisplayCurrency(code);
    Navigator.pop(context);
  }

  List<Widget> _sections() {
    final term = _query.text.trim().toLowerCase();
    final favorites = store.favoriteCurrencies.toSet();
    final codes =
        {
            ...currencyNames.keys,
            store.currencyCode,
            store.displayCurrencyCode,
            ...favorites,
          }.where((code) {
            return code.toLowerCase().contains(term) ||
                (currencyNames[code] ?? '').toLowerCase().contains(term);
          }).toList()
          ..sort((a, b) {
            if (a == b) return 0;
            if (a == store.displayCurrencyCode) return -1;
            if (b == store.displayCurrencyCode) return 1;
            return (currencyNames[a] ?? a).compareTo(currencyNames[b] ?? b);
          });
    final pinned = codes.where(favorites.contains).toList();
    final others = codes.where((code) => !favorites.contains(code)).toList();

    Widget tile(String code) => _CurrencyRow(
      key: ValueKey('currency-row-$code'),
      store: store,
      code: code,
      onChoose: () => _choose(code),
      onEdit: () => _editRate(code),
      onStar: () => store.toggleFavoriteCurrency(code),
    );
    return [
      if (pinned.isNotEmpty) ...[
        const _Caption('FAVORITES'),
        ...pinned.map(tile),
      ],
      if (others.isNotEmpty) ...[
        _Caption(term.isEmpty ? 'ALL CURRENCIES' : 'MATCHING CURRENCIES'),
        ...others.map(tile),
      ],
      if (codes.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 24),
          child: Column(
            children: [
              const Icon(Icons.search_off_rounded, color: InkColors.muted),
              const SizedBox(height: 8),
              const Text(
                'No matching currencies',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              TextButton(onPressed: _clear, child: const Text('Clear search')),
            ],
          ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final phone = usePhoneLayout(context);
    final typing = phone && MediaQuery.viewInsetsOf(context).bottom > 0;
    final content = ListenableBuilder(
      listenable: store,
      builder: (_, _) {
        final header = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('Display currency', style: titleStyle(26)),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  tooltip: 'Close currency picker',
                  icon: const Icon(Icons.close_rounded, size: 20),
                ),
              ],
            ),
            if (!typing) ...[
              Text(
                'Your original prices stay in ${store.currencyCode}. Star currencies to keep them at the top.',
                style: const TextStyle(
                  fontSize: 13,
                  color: InkColors.muted,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 14),
            ],
            if (phone)
              MobileSearchField(
                key: const ValueKey('currency-search'),
                controller: _query,
                hint: 'Search currencies',
                onChanged: _search,
                onClear: _clear,
              )
            else
              TextField(
                key: const ValueKey('currency-search'),
                controller: _query,
                onChanged: _search,
                textInputAction: TextInputAction.search,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: 'Search currencies',
                  hintText: 'Name or currency code',
                  prefixIcon: const Icon(Icons.search_rounded, size: 21),
                  suffixIcon: _query.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          onPressed: _clear,
                          icon: const Icon(Icons.close_rounded, size: 17),
                        ),
                ),
              ),
          ],
        );
        final info = Text(
          'Reference rates · $currencyRateSource · $currencyRateDate',
          style: const TextStyle(
            color: InkColors.muted,
            fontSize: 12,
            height: 1.4,
          ),
        );
        final entries = _sections();
        return LayoutBuilder(
          builder: (context, box) {
            final narrow = box.maxWidth < 370;
            final inset = narrow ? 14.0 : 20.0;
            final heading = Padding(
              key: _headerKey,
              padding: EdgeInsets.fromLTRB(inset, 12, inset, 12),
              child: header,
            );
            final source = Padding(
              padding: EdgeInsets.symmetric(horizontal: inset, vertical: 11),
              child: info,
            );
            // Keep the whole sheet reachable on short screens with a keyboard.
            if (box.maxHeight <
                230 + MediaQuery.textScalerOf(context).scale(130)) {
              return ListView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                controller: _rows,
                children: [heading, ...entries, source],
              );
            }
            return Column(
              children: [
                heading,
                const Divider(height: 1),
                Expanded(
                  child: ListView.builder(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    controller: _rows,
                    padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                    itemCount: entries.length,
                    itemBuilder: (_, i) => entries[i],
                  ),
                ),
                const Divider(height: 1),
                Align(alignment: Alignment.centerLeft, child: source),
              ],
            );
          },
        );
      },
    );
    if (phone) {
      return Scaffold(body: SafeArea(child: content));
    }
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480, maxHeight: 580),
        child: content,
      ),
    );
  }
}

class _Caption extends StatelessWidget {
  const _Caption(this.label);
  final String label;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 15, 12, 6),
    child: Text(
      label,
      style: const TextStyle(
        fontSize: 10,
        color: InkColors.muted,
        fontWeight: FontWeight.w700,
        letterSpacing: 1.2,
      ),
    ),
  );
}

class _CurrencyRow extends StatelessWidget {
  const _CurrencyRow({
    super.key,
    required this.store,
    required this.code,
    required this.onChoose,
    required this.onEdit,
    required this.onStar,
  });
  final PlannerStore store;
  final String code;
  final VoidCallback onChoose, onEdit, onStar;

  @override
  Widget build(BuildContext context) {
    final name = currencyNames[code] ?? code;
    final selected = store.displayCurrencyCode == code;
    final isBase = code == store.currencyCode;
    final saved = store.favoriteCurrencies.contains(code);
    final rate = store.rateFor(code);
    final subtitle = isBase
        ? 'Original currency'
        : rate == null
        ? 'Enter an exchange rate'
        : '1 ${store.currencyCode} ≈ ${_rateText(rate)} $code${store.hasCustomRate(code) ? ' · Custom' : ''}';
    return Material(
      color: selected ? InkColors.pale : Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              button: true,
              selected: selected,
              label: '$code, $name. $subtitle',
              excludeSemantics: true,
              onTap: onChoose,
              child: InkWell(
                key: ValueKey('currency-select-$code'),
                excludeFromSemantics: true,
                borderRadius: BorderRadius.circular(9),
                onTap: onChoose,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 60),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 6,
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 40,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              code,
                              style: const TextStyle(
                                fontSize: 13,
                                color: InkColors.plum,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                name,
                                style: const TextStyle(
                                  color: InkColors.ink,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                subtitle,
                                style: const TextStyle(
                                  color: InkColors.muted,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (selected)
                          const Padding(
                            padding: EdgeInsets.only(left: 4),
                            child: Icon(
                              Icons.check_rounded,
                              size: 15,
                              color: InkColors.plum,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (!isBase)
            IconButton(
              key: ValueKey('currency-rate-$code'),
              tooltip: 'Edit exchange rate for $code',
              onPressed: onEdit,
              icon: const Icon(
                Icons.edit_outlined,
                color: InkColors.muted,
                size: 17,
              ),
            ),
          IconButton(
            key: ValueKey('currency-favorite-$code'),
            tooltip: saved
                ? 'Remove $code from favorites'
                : 'Add $code to favorites',
            onPressed: onStar,
            icon: Icon(
              saved ? Icons.star_rounded : Icons.star_border_rounded,
              color: saved ? InkColors.rose : InkColors.muted,
              size: 22,
            ),
          ),
        ],
      ),
    );
  }
}

class _RateDialog extends StatefulWidget {
  const _RateDialog({required this.store, required this.code});
  final PlannerStore store;
  final String code;
  @override
  State<_RateDialog> createState() => _RateDialogState();
}

class _RateDialogState extends State<_RateDialog> {
  late final TextEditingController _rate;
  String? _error;
  @override
  void initState() {
    super.initState();
    final current = widget.store.rateFor(widget.code);
    _rate = TextEditingController(
      text: current == null ? '' : current.toString(),
    );
  }

  @override
  void dispose() {
    _rate.dispose();
    super.dispose();
  }

  void _apply() {
    final entered = double.tryParse(_rate.text.trim());
    if (entered == null || !entered.isFinite || entered <= 0) {
      setState(() => _error = 'Enter a positive exchange rate.');
      return;
    }
    try {
      widget.store.selectDisplayCurrency(widget.code, rate: entered);
    } on ArgumentError {
      setState(
        () => _error = 'This exchange rate is outside the supported range.',
      );
      return;
    }
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final base = widget.store.currencyCode, code = widget.code;
    final bundled =
        currencyUsdRates[base] != null && currencyUsdRates[code] != null;
    final custom = widget.store.hasCustomRate(code);
    final isSelected = widget.store.displayCurrencyCode == code;
    return PlannerEditor(
      width: 360,
      title: 'Exchange rate',
      titleSize: 25,
      submit: isSelected ? 'Save rate' : 'Use $code',
      onSubmit: _apply,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'How many $code equal 1 $base?',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          Text(
            bundled
                ? 'Bundled rate · 1 $base ≈ ${_rateText(currencyUsdRates[code]! / currencyUsdRates[base]!)} $code · $currencyRateDate'
                : 'Enter a rate from your bank or vendor.',
            style: const TextStyle(fontSize: 13, color: InkColors.muted),
          ),
          const SizedBox(height: 15),
          TextField(
            controller: _rate,
            autofocus: usePhoneLayout(context),
            key: const ValueKey('currency-rate-input'),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            autocorrect: false,
            enableSuggestions: false,
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            onSubmitted: (_) => _apply(),
            decoration: InputDecoration(
              labelText: '$code per $base',
              errorText: _error,
              errorMaxLines: 3,
            ),
          ),
          if (custom && bundled)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () {
                  widget.store.resetRate(code);
                  widget.store.selectDisplayCurrency(code);
                  Navigator.pop(context, true);
                },
                child: const Text('Use reference rate'),
              ),
            ),
        ],
      ),
    );
  }
}
