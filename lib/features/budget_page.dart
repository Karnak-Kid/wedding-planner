import 'dart:convert';
import 'dart:typed_data';

import 'package:cupertino_ui/cupertino_ui.dart' as cupertino;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../design.dart';
import '../mobile.dart';
import '../planner.dart';
import '../venue_photo_import.dart';
import 'budget_art.dart';
import 'currency_picker.dart';

part 'budget_option_order.dart';
part 'budget_phone.dart';
part 'copy_item_picker.dart';
part 'cost_choice_button.dart';
part 'cost_choices_dialog.dart';

class BudgetPage extends StatefulWidget {
  const BudgetPage({
    super.key,
    required this.store,
    this.photoPicker = pickVenuePhoto,
  });

  final PlannerStore store;
  final Future<Uint8List?> Function() photoPicker;

  @override
  State<BudgetPage> createState() => _BudgetPageState();
}

class _BudgetPageState extends State<BudgetPage> {
  PlannerStore get store => widget.store;
  final Set<String> _changingPhotos = {};

  Future<void> _changePhoto(BudgetOption option, {bool remove = false}) async {
    final id = option.id;
    if (_changingPhotos.contains(id)) return;
    try {
      String? encoded;
      if (remove) {
        final confirmed = await confirmPlannerAction(
          context,
          title: 'Remove venue photo?',
          message:
              'The illustration for ${option.name} will return. Your original image file will stay on your device.',
          confirm: 'Remove photo',
        );
        if (!confirmed || !mounted) return;
      }
      setState(() => _changingPhotos.add(id));
      if (!remove) {
        final bytes = await widget.photoPicker();
        if (bytes == null || !mounted) return;
        encoded = base64Encode(bytes);
      }
      if (_byId(id) == null) return;
      final saved = await store.setVenuePhoto(id, encoded);
      if (!saved && mounted && _byId(id) != null) {
        _photoMessage(
          'Couldn’t save the photo change. Check the available storage and try again.',
        );
      }
    } on VenuePhotoException catch (error) {
      if (mounted) _photoMessage(error.message);
    } catch (_) {
      if (mounted) {
        _photoMessage(
          'Couldn’t use that photo. Try another JPEG or PNG image.',
        );
      }
    } finally {
      if (mounted && _changingPhotos.contains(id)) {
        setState(() => _changingPhotos.remove(id));
      }
    }
  }

  void _photoMessage(String message) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));

  Future<void> _editOption(
    BuildContext context, [
    BudgetOption? original,
  ]) async {
    final result = await showPlannerEditor<BudgetOption>(
      context: context,
      barrierDismissible: true,
      builder: (_) => _OptionEditor(
        original: original,
        guests: store.selectedOption?.guests ?? 100,
      ),
    );
    if (result == null || !mounted) return;
    if (original == null) {
      store.saveOption(result);
    } else {
      final latest = _byId(original.id);
      if (latest == null) return;
      store.saveOption(
        latest.copyWith(
          name: result.name,
          description: result.description,
          guests: result.guests,
        ),
      );
    }
    store.selectOption(result.id);
  }

  Future<void> _editItem(
    BuildContext context,
    BudgetOption option, [
    CostItem? item,
  ]) async {
    final edited = await showPlannerEditor<CostItem>(
      context: context,
      barrierDismissible: true,
      builder: (_) =>
          _ItemEditor(original: item, entry: _MoneyEntry(store, item?.amount)),
    );
    if (edited == null || !mounted) return;
    final current = _byId(option.id);
    if (current == null) return;
    if (item != null && !current.items.any((old) => old.id == item.id)) return;
    store.saveOption(
      current.copyWith(
        items: [
          for (final old in current.items)
            if (old.id != edited.id) old else edited,
          if (!current.items.any((old) => old.id == edited.id)) edited,
        ],
      ),
    );
  }

  void _updateItem(
    BudgetOption option,
    String itemId,
    CostItem Function(CostItem) change,
  ) {
    final current = _byId(option.id);
    if (current == null) return;
    final index = current.items.indexWhere((old) => old.id == itemId);
    if (index < 0) return;
    final old = current.items[index];
    final changed = change(old);
    if (identical(old, changed)) return;
    final items = [...current.items]..[index] = changed;
    store.saveOption(current.copyWith(items: items));
  }

  Future<void> _manageQuotes(
    BuildContext context,
    BudgetOption option,
    CostItem item,
  ) async {
    final result = await showCostChoicesDialog(
      context,
      store,
      item,
      option.guests,
    );
    if (!mounted ||
        result == null ||
        identical(result, item) ||
        result.choices.isEmpty) {
      return;
    }
    _updateItem(
      option,
      item.id,
      (old) => old.withChoices(result.choices, result.selectedChoiceId!),
    );
  }

  void _chooseQuote(BudgetOption option, CostItem item, String quoteId) {
    _updateItem(option, item.id, (old) {
      if (old.selectedChoiceId == quoteId ||
          !old.choices.any((c) => c.id == quoteId)) {
        return old;
      }
      return old.selectChoice(quoteId);
    });
  }

  BudgetOption? _byId(String id) {
    for (final option in store.options) {
      if (option.id == id) return option;
    }
    return null;
  }

  Future<void> _setBudget(BuildContext context) async {
    final result = await showPlannerEditor<double>(
      context: context,
      barrierDismissible: true,
      builder: (_) => _BudgetEditor(entry: _MoneyEntry(store, store.budget)),
    );
    if (mounted && result != null && result != store.budget) {
      store.setBudget(result, store.currencyCode);
    }
  }

  Future<void> _optionAction(
    BuildContext context,
    BudgetOption option,
    String action,
  ) async {
    if (action == 'edit') {
      await _editOption(context, option);
    } else if (action == 'photo' || action == 'removePhoto') {
      await _changePhoto(option, remove: action == 'removePhoto');
    } else if (action == 'copy') {
      final copy = option.copyWith(
        id: newId(),
        name: '${option.name} (copy)',
        items: [for (final item in option.items) item.duplicate()],
      );
      store.saveOption(copy);
      store.selectOption(copy.id);
    } else if (action == 'delete' &&
        await _confirmDelete(
          context,
          option.name,
          'This will remove this option and its line items.',
        )) {
      if (mounted) store.deleteOption(option.id);
    }
  }

  Future<void> _deleteItem(
    BuildContext context,
    BudgetOption option,
    CostItem item,
  ) async {
    if (!await _confirmDelete(
      context,
      item.name,
      item.choices.isEmpty
          ? 'This cost will be removed from ${option.name}.'
          : 'This will remove the line item and all of its quotes from ${option.name}.',
    )) {
      return;
    }
    if (!mounted) return;
    final current = _byId(option.id);
    if (current != null) {
      store.saveOption(
        current.copyWith(
          items: current.items.where((e) => e.id != item.id).toList(),
        ),
      );
    }
  }

  Widget _cards(
    double cardWidth, {
    int columns = 1,
    ValueChanged<String>? onMoved,
  }) => _OptionCards(
    store: store,
    options: store.options,
    cardWidth: cardWidth,
    columns: columns,
    changingPhotos: _changingPhotos,
    onMenu: (option, action) => _optionAction(context, option, action),
    onMoved: onMoved,
  );

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: store,
    builder: (context, _) => LayoutBuilder(
      builder: (context, constraints) {
        final outer = constraints.maxWidth;
        final phone = usePhoneLayout(context);
        final inset = phone || outer < 520
            ? 18.0
            : outer < 875
            ? 26.0
            : outer > 1480
            ? (outer - 1400) / 2
            : 40.0;
        final wide = outer - 2 * inset;
        final option = store.selectedOption;
        final summary = _Summary(
          store: store,
          option: option,
          onEdit: () => _setBudget(context),
        );
        final empty = _EmptyBlock(
          icon: Icons.villa_outlined,
          title: 'Plan your first option',
          description: 'Give your idea a name and guest count, then add the costs you want to compare.',
          action: 'Add option',
          onPressed: () => _editOption(context),
        );
        // Keep the cards and line items on one scroll surface so dragging
        // a line item to either edge can scroll the entire page.
        Widget page(Widget header) => CustomScrollView(
          key: const PageStorageKey('budget-page'),
          primary: phone ? true : null,
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                inset,
                phone ? 12 : (outer < 600 ? 22 : 30),
                inset,
                phone ? 32 : 44,
              ),
              sliver: SliverMainAxisGroup(
                slivers: [
                  SliverToBoxAdapter(child: header),
                  if (option != null)
                    _Breakdown(
                      key: ValueKey(('costs', option.id)),
                      option: option,
                      store: store,
                      compact: phone || wide < 570,
                      onAdd: () => _editItem(context, option),
                      onEdit: (item) => _editItem(context, option, item),
                      onManageQuotes: (item) =>
                          _manageQuotes(context, option, item),
                      onChooseQuote: (item, id) =>
                          _chooseQuote(option, item, id),
                      onDelete: (item) => _deleteItem(context, option, item),
                    ),
                ],
              ),
            ),
          ],
        );

        if (phone) {
          return page(
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                MobilePageHeading(
                  title: 'Event budget',
                  action: 'Add option',
                  onPressed: () => _editOption(context),
                ),
                const SizedBox(height: 14),
                summary,
                if (option == null) ...[
                  const SizedBox(height: 18),
                  empty,
                ] else ...[
                  const SizedBox(height: 8),
                  _OptionStrip(
                    width: wide,
                    options: store.options,
                    selected: option.id,
                    onSelect: store.selectOption,
                    cards: (width, onMoved) => _cards(width, onMoved: onMoved),
                  ),
                  const SizedBox(height: 10),
                ],
              ],
            ),
          );
        }
        final actions = Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Tooltip(
              message: 'Change currency',
              child: OutlinedButton.icon(
                onPressed: () => showCurrencyPicker(context, store),
                icon: const Icon(Icons.currency_exchange, size: 17),
                label: Text('Currency · ${store.displayCurrencyCode}'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: InkColors.plum,
                  minimumSize: const Size(0, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(9),
                  ),
                ),
              ),
            ),
            _AddOptionButton(onPressed: () => _editOption(context)),
          ],
        );
        return page(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const _Eyebrow('PLANNING STUDIO'),
              const SizedBox(height: 9),
              if (wide >= 770 &&
                  MediaQuery.textScalerOf(context).scale(14) <= 17)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    const Expanded(child: _TitleBlock()),
                    const SizedBox(width: 18),
                    actions,
                  ],
                )
              else ...[
                const _TitleBlock(),
                const SizedBox(height: 15),
                actions,
              ],
              const SizedBox(height: 24),
              summary,
              const SizedBox(height: 28),
              Row(
                children: [
                  Expanded(
                    child: Text('Compare options', style: titleStyle(26)),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${store.options.length} ${store.options.length == 1 ? 'option' : 'options'}',
                    style: const TextStyle(
                      color: InkColors.muted,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              Text(
                store.options.any(
                      (option) => option.items.any((item) => item.isExample),
                    )
                    ? 'Select an option to explore its costs. Replace example prices with your quotes.'
                    : 'Select an option to explore its costs.',
                style: const TextStyle(color: InkColors.muted, fontSize: 14),
              ),
              const SizedBox(height: 14),
              if (store.options.isEmpty)
                empty
              else
                LayoutBuilder(
                  builder: (context, box) {
                    final columns = box.maxWidth >= 778
                        ? 3
                        : box.maxWidth >= 510
                        ? 2
                        : 1;
                    final cardWidth =
                        (box.maxWidth - _optionGap * (columns - 1)) / columns;
                    return _cards(cardWidth, columns: columns);
                  },
                ),
              if (option != null) const SizedBox(height: 28),
            ],
          ),
        );
      },
    ),
  );
}

class _TitleBlock extends StatelessWidget {
  const _TitleBlock();
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('Event budget', style: titleStyle(42).copyWith(height: 1.05)),
      const SizedBox(height: 7),
      const Text(
        'Explore the possibilities and see how each celebration adds up.',
        style: TextStyle(fontSize: 14, color: InkColors.muted, height: 1.45),
      ),
    ],
  );
}

class _AddOptionButton extends StatelessWidget {
  const _AddOptionButton({required this.onPressed});
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) => FilledButton.icon(
    onPressed: onPressed,
    icon: const Icon(Icons.add_rounded, size: 19),
    label: const Text('Add option'),
    style: FilledButton.styleFrom(
      backgroundColor: InkColors.plum,
      foregroundColor: Colors.white,
      minimumSize: const Size(0, 44),
      padding: const EdgeInsets.symmetric(horizontal: 18),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
    ),
  );
}

class _Eyebrow extends StatelessWidget {
  const _Eyebrow(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(width: 19, height: 1.5, color: InkColors.rose),
      const SizedBox(width: 8),
      Text(
        text,
        style: const TextStyle(
          color: InkColors.rose,
          fontWeight: FontWeight.w700,
          fontSize: 10,
          letterSpacing: 1.9,
        ),
      ),
    ],
  );
}

class _Summary extends StatelessWidget {
  const _Summary({
    required this.store,
    required this.option,
    required this.onEdit,
  });
  final PlannerStore store;
  final BudgetOption? option;
  final VoidCallback onEdit;
  @override
  Widget build(BuildContext context) {
    final total = option?.total ?? 0.0;
    final remaining = store.remainingBudget(total);
    const soft = Color(0xffeedee4);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: InkColors.plum,
        borderRadius: BorderRadius.circular(15),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(15),
        child: Stack(
          children: [
            const Positioned(
              right: -10,
              bottom: -6,
              width: 115,
              height: 130,
              child: IgnorePointer(child: CustomPaint(painter: BudgetSprig())),
            ),
            LayoutBuilder(
              builder: (context, box) {
                if (usePhoneLayout(context)) {
                  return _PhoneTotals(
                    store: store,
                    option: option,
                    onEdit: onEdit,
                    compact:
                        box.maxWidth <
                        MediaQuery.textScalerOf(context).scale(13) * 24,
                  );
                }
                final large = box.maxWidth >= 645;
                final mainMetric = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.account_balance_wallet_outlined,
                          size: 15,
                          color: soft,
                        ),
                        SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            'PROJECTED TOTAL',
                            style: TextStyle(
                              color: soft,
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        store.money(total),
                        style: titleStyle(large ? 43 : 37)
                            .copyWith(color: Colors.white, height: 1.12),
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      option?.name ?? 'No option selected',
                      style: const TextStyle(color: soft, fontSize: 13),
                    ),
                  ],
                );
                final details = Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 3,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            remaining < 0 ? 'Over budget' : 'Budget remaining',
                            style: const TextStyle(color: soft, fontSize: 12),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            store.money(remaining.abs()),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 22,
                              fontWeight: FontWeight.w600,
                              height: 1.15,
                            ),
                          ),
                          const SizedBox(height: 4),
                          InkWell(
                            onTap: onEdit,
                            borderRadius: BorderRadius.circular(4),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 5),
                              child: Wrap(
                                spacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    'of ${store.money(store.budget)}',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: soft,
                                      decoration: TextDecoration.underline,
                                      decorationColor: soft,
                                    ),
                                  ),
                                  const Icon(
                                    Icons.edit_outlined,
                                    size: 12,
                                    color: soft,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Guest count',
                            style: TextStyle(color: soft, fontSize: 12),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            option == null ? '—' : '${option!.guests}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 22,
                              fontWeight: FontWeight.w600,
                              height: 1.15,
                            ),
                          ),
                          if (option != null && option!.guests > 0) ...[
                            const SizedBox(height: 7),
                            Text(
                              '${store.money(total / option!.guests)} / guest',
                              style: const TextStyle(color: soft, fontSize: 12),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                );
                return Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: large ? 26 : 20,
                    vertical: large ? 21 : 18,
                  ),
                  child: large
                      ? Row(
                          children: [
                            Expanded(flex: 5, child: mainMetric),
                            Container(
                              height: 62,
                              width: 1,
                              color: Colors.white24,
                            ),
                            const SizedBox(width: 24),
                            Expanded(flex: 7, child: details),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            mainMetric,
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 12),
                              child: Divider(height: 1, color: Colors.white24),
                            ),
                            details,
                          ],
                        ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _OptionCard extends StatelessWidget {
  const _OptionCard({
    required this.option,
    required this.grip,
    required this.showActionLabels,
    required this.canMoveEarlier,
    required this.canMoveLater,
    required this.active,
    required this.compact,
    required this.changingPhoto,
    required this.total,
    required this.onSelect,
    required this.onMenu,
  });
  final BudgetOption option;
  final Widget? grip;
  final bool showActionLabels;
  final bool canMoveEarlier;
  final bool canMoveLater;
  final bool active;
  final bool compact;
  final bool changingPhoto;
  final String total;
  final VoidCallback onSelect;
  final ValueChanged<String> onMenu;
  @override
  Widget build(BuildContext context) {
    final phone = usePhoneLayout(context);
    final art = CustomPaint(
      painter: VenueIllustration(switch (option.id) {
        'glass' => 0,
        'willow' => 1,
        'seaside' => 2,
        _ => option.id.codeUnits.fold<int>(0, (sum, v) => sum + v),
      }),
      child: const SizedBox.expand(),
    );
    final hasPhoto = option.photoBase64 != null;
    final thumbnail = _VenueThumbnail(
      photo: option.photoBase64,
      name: option.name,
      illustration: art,
    );
    final photoControl = _PhotoButton(
      hasPhoto: hasPhoto,
      venue: option.name,
      busy: changingPhoto,
      onPressed: () => onMenu('photo'),
    );
    final selected = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: InkColors.plum,
        borderRadius: BorderRadius.circular(15),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.check_rounded, color: Colors.white, size: 12),
          SizedBox(width: 3),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                'Selected',
                maxLines: 1,
                style: TextStyle(
                  fontSize: 10,
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          option.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: titleStyle(phone ? 18 : 21).copyWith(height: 1.16),
        ),
        if (!compact && option.description.trim().isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            option.description,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: InkColors.muted, fontSize: 12),
          ),
        ],
        const Spacer(),
        SizedBox(height: phone ? 4 : 9),
        Wrap(
          spacing: 10,
          runSpacing: 3,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              total,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: InkColors.plum,
                fontSize: phone ? 15 : 17,
              ),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.people_outline_rounded,
                  size: 16,
                  color: InkColors.muted,
                ),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    _guestCount(option.guests),
                    style: const TextStyle(
                      color: InkColors.muted,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
            if (!phone && option.items.any((item) => item.isExample))
              const Text(
                'Sample prices',
                style: TextStyle(color: InkColors.muted, fontSize: 12),
              ),
          ],
        ),
      ],
    );
    return Material(
      color: InkColors.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: active ? InkColors.plum : InkColors.line,
          width: active ? 1.8 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Semantics(
              selected: active,
              button: phone ? true : null,
              child: InkWell(
                onTap: onSelect,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      height: phone
                          ? 72
                          : compact
                          ? 76
                          : 88,
                      child: Stack(
                        children: [
                          Positioned.fill(child: ClipRect(child: thumbnail)),
                          if (active)
                            Positioned(
                              left: 11,
                              top: 12,
                              right: 58,
                              child: Align(
                                alignment: Alignment.topLeft,
                                child: selected,
                              ),
                            ),
                          Positioned(right: 3, top: 2, child: photoControl),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: phone
                            ? const EdgeInsets.fromLTRB(13, 9, 13, 10)
                            : const EdgeInsets.fromLTRB(16, 11, 16, 12),
                        child: info,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const Divider(height: 1, color: InkColors.line),
          _toolbar(hasPhoto),
        ],
      ),
    );
  }

  // Keep gestures on the controls independent of selecting the card.
  Widget _toolbar(bool hasPhoto) {
    final menu = _BudgetMenu(
      name: option.name,
      onSelected: onMenu,
      actions: [
        const _BudgetAction('edit', 'Edit option', icon: Icons.edit_outlined),
        const _BudgetAction(
          'copy',
          'Duplicate option',
          icon: Icons.copy_rounded,
        ),
        if (canMoveEarlier)
          const _BudgetAction(
            'earlier',
            'Move earlier',
            icon: Icons.arrow_back_rounded,
          ),
        if (canMoveLater)
          const _BudgetAction(
            'later',
            'Move later',
            icon: Icons.arrow_forward_rounded,
          ),
        _BudgetAction(
          'photo',
          hasPhoto ? 'Change photo' : 'Add photo',
          icon: hasPhoto
              ? Icons.photo_camera_outlined
              : Icons.add_photo_alternate_outlined,
          enabled: !changingPhoto,
        ),
        if (hasPhoto)
          _BudgetAction(
            'removePhoto',
            'Remove photo',
            icon: Icons.hide_image_outlined,
            enabled: !changingPhoto,
            destructive: true,
          ),
        const _BudgetAction(
          'delete',
          'Delete option',
          icon: Icons.delete_outline_rounded,
          destructive: true,
        ),
      ],
    );
    final editLabel = 'Edit ${option.name}';
    void edit() => onMenu('edit');

    return Row(
      children: [
        ?grip,
        const Spacer(),
        Tooltip(
          message: editLabel,
          excludeFromSemantics: true,
          child: Semantics(
            label: editLabel,
            button: true,
            onTap: edit,
            excludeSemantics: true,
            child: TextButton(
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 48),
                foregroundColor: InkColors.plum,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              onPressed: edit,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.edit_outlined, size: 17),
                  if (showActionLabels) ...[
                    const SizedBox(width: 6),
                    const Text(
                      'Edit',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        const SizedBox(
          height: 18,
          child: VerticalDivider(width: 1, color: InkColors.line),
        ),
        SizedBox.square(dimension: 48, child: menu),
      ],
    );
  }
}

class _PhotoButton extends StatelessWidget {
  const _PhotoButton({
    required this.hasPhoto,
    required this.venue,
    required this.busy,
    required this.onPressed,
  });
  final bool hasPhoto, busy;
  final String venue;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final tooltip = hasPhoto
        ? 'Change photo for $venue'
        : 'Add photo to $venue';
    final icon = busy
        ? const SizedBox.square(
            dimension: 15,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : Icon(
            hasPhoto
                ? Icons.photo_camera_outlined
                : Icons.add_photo_alternate_outlined,
            size: 18,
            color: InkColors.plum,
          );
    return Tooltip(
      message: tooltip,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        enabled: !busy,
        label: busy ? 'Updating photo for $venue' : tooltip,
        onTap: busy ? null : onPressed,
        excludeSemantics: true,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: busy ? null : onPressed,
            child: SizedBox.square(
              dimension: 48,
              child: Center(
                child: Ink(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: InkColors.surface,
                    border: Border.all(color: InkColors.line),
                    shape: BoxShape.circle,
                  ),
                  child: Center(child: icon),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _VenueThumbnail extends StatefulWidget {
  const _VenueThumbnail({
    required this.photo,
    required this.name,
    required this.illustration,
  });
  final String? photo;
  final String name;
  final Widget illustration;
  @override
  State<_VenueThumbnail> createState() => _VenueThumbnailState();
}

class _VenueThumbnailState extends State<_VenueThumbnail> {
  Uint8List? _bytes;
  void _readPhoto() {
    final photo = widget.photo;
    try {
      _bytes = photo == null ? null : base64Decode(photo);
    } on FormatException {
      _bytes = null;
    }
  }

  @override
  void initState() {
    super.initState();
    _readPhoto();
  }

  @override
  void didUpdateWidget(covariant _VenueThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.photo != widget.photo) _readPhoto();
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    if (bytes == null) return widget.illustration;
    return Image.memory(
      bytes,
      fit: BoxFit.cover,
      semanticLabel: 'Photo of ${widget.name}',
      errorBuilder: (context, error, stack) => widget.illustration,
    );
  }
}

class _Breakdown extends StatefulWidget {
  const _Breakdown({
    super.key,
    required this.option,
    required this.store,
    required this.compact,
    required this.onAdd,
    required this.onEdit,
    required this.onManageQuotes,
    required this.onChooseQuote,
    required this.onDelete,
  });
  final BudgetOption option;
  final PlannerStore store;
  final bool compact;
  final VoidCallback onAdd;
  final ValueChanged<CostItem> onEdit;
  final ValueChanged<CostItem> onManageQuotes;
  final void Function(CostItem, String) onChooseQuote;
  final ValueChanged<CostItem> onDelete;

  @override
  State<_Breakdown> createState() => _BreakdownState();
}

class _BreakdownState extends State<_Breakdown> {
  Key _order = UniqueKey();
  final _keyboardFocus = FocusNode();
  String? _keyboardItem;

  @override
  void didUpdateWidget(_Breakdown oldWidget) {
    super.didUpdateWidget(oldWidget);
    final before = oldWidget.option.items;
    final after = widget.option.items;
    // A drag recognizer remembers an index from pointer down. Discard it
    // if a collaborator moves rows, even before the drag has started.
    if (identical(before, after)) return;
    if (before.length != after.length ||
        after.asMap().entries.any((e) => before[e.key].id != e.value.id)) {
      _order = UniqueKey();
    }
  }

  @override
  void dispose() {
    _keyboardFocus.dispose();
    super.dispose();
  }

  Future<void> _copyItem(CostItem item, {bool chooseOption = false}) async {
    final store = widget.store;
    final sourceId = widget.option.id;
    final destination = chooseOption
        ? await _pickCopyDestination(context, store, sourceId, item.id)
        : null;
    if (!mounted ||
        widget.store != store ||
        (chooseOption && destination == null)) {
      return;
    }
    final copy = store.copyItem(sourceId, item.id, toOptionId: destination?.id);
    final message = copy == null
        ? 'Couldn’t copy this item. The item or option is no longer available.'
        : destination == null
        ? 'Duplicated “${copy.name}”.'
        : 'Copied “${copy.name}” to ${destination.name}.';
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          persist: false,
          action: destination == null || copy == null
              ? null
              : SnackBarAction(
                  label: 'View',
                  onPressed: () {
                    if (mounted && widget.store == store) {
                      store.selectOption(destination.id);
                    }
                  },
                ),
        ),
      );
  }

  Widget _rows() {
    final option = widget.option;
    final items = option.items;
    final canCopyTo = widget.store.options.length > 1;
    void move(int from, int to, {bool keyboard = false}) {
      final id = items[from].id;
      final moved = widget.store.reorderItem(
        option.id,
        id,
        relativeToId: items[to].id,
        after: to > from,
      );
      if (!moved || !keyboard) return;
      _keyboardItem = id;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _keyboardFocus.context == null) return;
        _keyboardFocus.requestFocus();
        Scrollable.ensureVisible(
          _keyboardFocus.context!,
          alignmentPolicy: to > from
              ? ScrollPositionAlignmentPolicy.keepVisibleAtEnd
              : ScrollPositionAlignmentPolicy.keepVisibleAtStart,
        );
      });
    }

    return SliverReorderableList(
      key: _order,
      itemCount: items.length,
      onReorderItem: move,
      proxyDecorator: (child, index, animation) => AnimatedBuilder(
        animation: animation,
        child: child,
        builder: (_, child) => Material(
          color: InkColors.surface,
          elevation: 5 * animation.value,
          shadowColor: InkColors.plum,
          borderRadius: BorderRadius.circular(10),
          child: child,
        ),
      ),
      itemBuilder: (_, i) {
        final item = items[i];
        final canMoveUp = i > 0;
        final canMoveDown = i < items.length - 1;
        return CallbackShortcuts(
          key: ValueKey(item.id),
          bindings: {
            if (canMoveUp)
              const SingleActivator(
                LogicalKeyboardKey.arrowUp,
                alt: true,
              ): () =>
                  move(i, i - 1, keyboard: true),
            if (canMoveDown)
              const SingleActivator(
                LogicalKeyboardKey.arrowDown,
                alt: true,
              ): () =>
                  move(i, i + 1, keyboard: true),
          },
          child: Column(
            children: [
              if (!widget.compact || i > 0)
                const Divider(height: 1, color: InkColors.line),
              _CostRow(
                item: item,
                store: widget.store,
                guests: option.guests,
                compact: widget.compact,
                focusNode: _keyboardItem == item.id ? _keyboardFocus : null,
                reorderIndex: items.length > 1 ? i : null,
                onMoveUp: canMoveUp ? () => move(i, i - 1) : null,
                onMoveDown: canMoveDown ? () => move(i, i + 1) : null,
                onEdit: () => widget.onEdit(item),
                onManageQuotes: () => widget.onManageQuotes(item),
                onChooseQuote: (id) => widget.onChooseQuote(item, id),
                onDuplicate: () => _copyItem(item),
                onCopyTo: canCopyTo
                    ? () => _copyItem(item, chooseOption: true)
                    : null,
                onDelete: () => widget.onDelete(item),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _heading(BuildContext context) {
    final option = widget.option;
    final phone = usePhoneLayout(context);
    final add = OutlinedButton.icon(
      onPressed: widget.onAdd,
      icon: const Icon(Icons.add, size: 16),
      label: const Text('Add item'),
      style: OutlinedButton.styleFrom(
        foregroundColor: InkColors.plum,
        side: const BorderSide(color: InkColors.line),
        minimumSize: const Size(0, 40),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (phone) ...[
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 6,
            children: [
              Text('Cost breakdown', style: titleStyle(22)),
              TextButton.icon(
                onPressed: widget.onAdd,
                icon: const Icon(Icons.add, size: 19),
                label: const Text('Add item'),
                style: TextButton.styleFrom(
                  foregroundColor: InkColors.plum,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
        ] else ...[
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Cost breakdown', style: titleStyle(26)),
                    const SizedBox(height: 4),
                    Text(
                      '${option.name} · ${option.items.length} ${option.items.length == 1 ? 'line item' : 'line items'}',
                      style: const TextStyle(
                        color: InkColors.muted,
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              add,
            ],
          ),
          const SizedBox(height: 14),
        ],
        if (option.items.isEmpty)
          const _EmptyBlock(
            icon: Icons.receipt_long_outlined,
            title: 'No costs yet',
            description: 'Add a fixed fee or a per-guest price to start estimating this option.',
          ),
      ],
    );
  }

  Widget _columns() => Container(
    decoration: const BoxDecoration(
      color: InkColors.pale,
      borderRadius: BorderRadius.vertical(top: Radius.circular(11)),
    ),
    padding: EdgeInsets.fromLTRB(
      widget.option.items.length > 1 ? 53 : 17,
      11,
      55,
      11,
    ),
    child: const Row(
      children: [
        Expanded(flex: 5, child: _ColumnLabel('LINE ITEM')),
        Expanded(flex: 3, child: _ColumnLabel('PRICING')),
        Expanded(
          flex: 2,
          child: Align(
            alignment: Alignment.centerRight,
            child: _ColumnLabel('AMOUNT'),
          ),
        ),
      ],
    ),
  );

  Widget _total() => Container(
    decoration: const BoxDecoration(
      border: Border(top: BorderSide(color: InkColors.line)),
    ),
    padding: EdgeInsets.fromLTRB(17, 14, widget.compact ? 15 : 55, 14),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      children: [
        const Text(
          'Projected total',
          style: TextStyle(fontWeight: FontWeight.w700, color: InkColors.ink),
        ),
        Text(
          widget.store.money(widget.option.total),
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: InkColors.plum,
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => SliverMainAxisGroup(
    slivers: [
      SliverToBoxAdapter(child: _heading(context)),
      if (widget.option.items.isNotEmpty)
        DecoratedSliver(
          decoration: BoxDecoration(
            border: Border.all(color: InkColors.line),
            borderRadius: BorderRadius.circular(12),
            color: InkColors.surface,
          ),
          sliver: SliverPadding(
            padding: const EdgeInsets.all(1),
            sliver: SliverMainAxisGroup(
              slivers: [
                if (!widget.compact) SliverToBoxAdapter(child: _columns()),
                _rows(),
                SliverToBoxAdapter(child: _total()),
              ],
            ),
          ),
        ),
    ],
  );
}

class _ColumnLabel extends StatelessWidget {
  const _ColumnLabel(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Text(
    text,
    style: const TextStyle(
      color: InkColors.muted,
      fontSize: 10,
      fontWeight: FontWeight.w700,
      letterSpacing: 1.3,
    ),
  );
}

IconData _categoryIcon(String name) {
  final value = name.toLowerCase();
  if (value.contains('venue')) return Icons.villa_outlined;
  if (value.contains('cater') ||
      value.contains('food') ||
      value.contains('drink')) {
    return Icons.restaurant_outlined;
  }
  if (value.contains('flor') ||
      value.contains('decor') ||
      value.contains('flower')) {
    return Icons.local_florist_outlined;
  }
  if (value.contains('photo') || value.contains('video')) {
    return Icons.camera_alt_outlined;
  }
  if (value.contains('music') || value.contains('entertain')) {
    return Icons.music_note_outlined;
  }
  if (value.contains('attire')) return Icons.checkroom_outlined;
  if (value.contains('travel') || value.contains('transport')) {
    return Icons.directions_car_outlined;
  }
  return Icons.receipt_long_outlined;
}

class _CostRow extends StatelessWidget {
  const _CostRow({
    required this.item,
    required this.store,
    required this.guests,
    required this.compact,
    required this.focusNode,
    required this.reorderIndex,
    required this.onMoveUp,
    required this.onMoveDown,
    required this.onEdit,
    required this.onManageQuotes,
    required this.onChooseQuote,
    required this.onDuplicate,
    required this.onCopyTo,
    required this.onDelete,
  });
  final CostItem item;
  final PlannerStore store;
  final int guests;
  final bool compact;
  final FocusNode? focusNode;
  final int? reorderIndex;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;
  final VoidCallback onEdit;
  final VoidCallback onManageQuotes;
  final ValueChanged<String> onChooseQuote;
  final VoidCallback onDuplicate;
  final VoidCallback? onCopyTo;
  final VoidCallback onDelete;
  @override
  Widget build(BuildContext context) {
    final phone = usePhoneLayout(context);
    final index = reorderIndex;
    final grip = index == null
        ? null
        : Semantics(
            container: true,
            identifier: 'budget-reorder-item-$index',
            label: 'Reorder ${item.name}',
            hint: phone ? null : 'Use Alt and the up or down arrow to reorder.',
            child: Tooltip(
              message: 'Drag to reorder',
              triggerMode: TooltipTriggerMode.manual,
              excludeFromSemantics: true,
              child: MouseRegion(
                cursor: SystemMouseCursors.grab,
                child: ReorderableDragStartListener(
                  index: index,
                  child: const SizedBox.square(
                    dimension: 48,
                    child: Icon(
                      Icons.drag_indicator_rounded,
                      size: 20,
                      color: InkColors.muted,
                    ),
                  ),
                ),
              ),
            ),
          );
    Widget editable(Widget child) => Material(
      color: Colors.transparent,
      child: InkWell(focusNode: focusNode, onTap: onEdit, child: child),
    );
    final pricing = item.perGuest
        ? '${store.money(item.amount)} × ${_guestCount(guests)}'
        : 'Fixed cost';
    final quoteButton = _CostChoiceButton(
      item: item,
      store: store,
      guests: guests,
      compact: compact,
      onManage: onManageQuotes,
      onChoose: onChooseQuote,
    );
    final menu = _BudgetMenu(
      name: item.name,
      onSelected: (action) {
        if (action == 'edit') onEdit();
        if (action == 'quotes') onManageQuotes();
        if (action == 'duplicate') onDuplicate();
        if (action == 'copyTo') onCopyTo?.call();
        if (action == 'up') onMoveUp?.call();
        if (action == 'down') onMoveDown?.call();
        if (action == 'delete') onDelete();
      },
      actions: [
        const _BudgetAction('edit', 'Edit item'),
        const _BudgetAction('quotes', 'Manage quotes'),
        const _BudgetAction('duplicate', 'Duplicate item'),
        if (onCopyTo != null)
          const _BudgetAction('copyTo', 'Copy to another option'),
        if (onMoveUp != null) const _BudgetAction('up', 'Move up'),
        if (onMoveDown != null) const _BudgetAction('down', 'Move down'),
        const _BudgetAction('delete', 'Delete item', destructive: true),
      ],
    );
    if (phone) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: editable(
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 2, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      children: [
                        Text(
                          item.name,
                          style: const TextStyle(
                            color: InkColors.ink,
                            fontWeight: FontWeight.w600,
                            fontSize: 15,
                          ),
                        ),
                        Text(
                          store.money(item.totalFor(guests)),
                          style: const TextStyle(
                            color: InkColors.plum,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      [
                        item.category,
                        pricing,
                        if (item.isExample) 'Example price',
                      ].join(' · '),
                      style: const TextStyle(
                        color: InkColors.muted,
                        fontSize: 13,
                      ),
                    ),
                    Align(alignment: Alignment.centerLeft, child: quoteButton),
                  ],
                ),
              ),
            ),
          ),
          Column(children: [menu, ?grip]),
        ],
      );
    }
    final info = Row(
      children: [
        if (!compact) ...[
          Container(
            width: 35,
            height: 35,
            decoration: BoxDecoration(
              color: InkColors.pale,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(
              _categoryIcon(item.category),
              color: InkColors.plum,
              size: 18,
            ),
          ),
          const SizedBox(width: 11),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.name,
                style: const TextStyle(
                  color: InkColors.ink,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                [
                  item.category,
                  if (compact) pricing,
                  if (item.isExample) 'Example price',
                ].join(' · '),
                style: const TextStyle(fontSize: 12, color: InkColors.muted),
              ),
              if (compact) quoteButton,
            ],
          ),
        ),
      ],
    );
    return Row(
      children: [
        ?grip,
        Expanded(
          child: editable(
            Padding(
              padding: EdgeInsets.fromLTRB(
                grip != null ? 5 : (compact ? 12 : 17),
                8,
                5,
                8,
              ),
              child: Row(
                children: [
                  Expanded(flex: 5, child: info),
                  if (!compact)
                    Expanded(
                      flex: 3,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            pricing,
                            style: const TextStyle(
                              fontSize: 13,
                              color: InkColors.muted,
                            ),
                          ),
                          quoteButton,
                        ],
                      ),
                    ),
                  Expanded(
                    flex: 2,
                    child: Text(
                      store.money(item.totalFor(guests)),
                      textAlign: TextAlign.right,
                      style: const TextStyle(
                        color: InkColors.ink,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  SizedBox(width: compact ? 32 : 50, child: menu),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _EmptyBlock extends StatelessWidget {
  const _EmptyBlock({
    required this.icon,
    required this.title,
    required this.description,
    this.action,
    this.onPressed,
  });
  final IconData icon;
  final String title;
  final String description;
  final String? action;
  final VoidCallback? onPressed;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(22),
    decoration: BoxDecoration(
      color: InkColors.surface,
      border: Border.all(color: InkColors.line),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Column(
      children: [
        Icon(icon, size: 28, color: InkColors.rose),
        const SizedBox(height: 9),
        Text(title, style: titleStyle(21)),
        const SizedBox(height: 6),
        Text(
          description,
          textAlign: TextAlign.center,
          style: const TextStyle(color: InkColors.muted),
        ),
        if (onPressed != null)
          TextButton(onPressed: onPressed, child: Text(action!)),
      ],
    ),
  );
}

Future<bool> _confirmDelete(
  BuildContext context,
  String name,
  String message,
) => confirmPlannerAction(
  context,
  title: 'Delete “$name”?',
  message: message,
  confirm: 'Delete',
);

class _EditorFrame extends StatelessWidget {
  const _EditorFrame({
    required this.title,
    required this.children,
    required this.submit,
    required this.onSave,
  });
  final String title, submit;
  final List<Widget> children;
  final VoidCallback onSave;
  @override
  Widget build(BuildContext context) => PlannerEditor(
    title: title,
    width: 405,
    submit: submit,
    onSubmit: onSave,
    content: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final child in children) ...[const SizedBox(height: 12), child],
      ],
    ),
  );
}

class _PricingMode extends StatelessWidget {
  const _PricingMode({required this.perGuest, required this.onChanged});
  final bool perGuest;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    if (usePhoneLayout(context)) {
      return MobileSegments<bool>(
        items: const {false: 'Fixed cost', true: 'Per guest'},
        value: perGuest,
        onChanged: onChanged,
      );
    }
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: SegmentedButton<bool>(
        segments: const [
          ButtonSegment(value: false, label: Text('Fixed cost')),
          ButtonSegment(value: true, label: Text('Per guest')),
        ],
        selected: {perGuest},
        onSelectionChanged: (selection) => onChanged(selection.single),
      ),
    );
  }
}

class _OptionEditor extends StatefulWidget {
  const _OptionEditor({required this.original, required this.guests});
  final BudgetOption? original;
  final int guests;
  @override
  State<_OptionEditor> createState() => _OptionEditorState();
}

class _OptionEditorState extends State<_OptionEditor> {
  late final _name = TextEditingController(text: widget.original?.name ?? '');
  late final _description = TextEditingController(
    text: widget.original?.description ?? '',
  );
  late final _guests = TextEditingController(
    text: '${widget.original?.guests ?? widget.guests}',
  );
  String? _nameError, _guestsError;
  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _guests.dispose();
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    final guests = int.tryParse(_guests.text.trim());
    setState(() {
      _nameError = name.isEmpty ? 'Enter a name for this option.' : null;
      _guestsError = guests == null || guests < 0 || guests > 1000000
          ? 'Enter a whole number from 0 to 1,000,000.'
          : null;
    });
    if (_nameError != null || _guestsError != null) return;
    Navigator.pop(
      context,
      BudgetOption(
        id: widget.original?.id ?? newId(),
        name: name,
        description: _description.text.trim(),
        guests: guests!,
        items: widget.original?.items ?? [],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => _EditorFrame(
    title: widget.original == null ? 'New event option' : 'Edit event option',
    submit: widget.original == null ? 'Create option' : 'Save changes',
    onSave: _save,
    children: [
      PlannerTextField(
        controller: _name,
        autofocus: true,
        textInputAction: TextInputAction.next,
        decoration: InputDecoration(
          labelText: 'Option name',
          hintText: 'e.g. Garden wedding',
          errorText: _nameError,
        ),
      ),
      PlannerTextField(
        controller: _description,
        minLines: 2,
        maxLines: 3,
        decoration: const InputDecoration(
          labelText: 'Description (optional)',
          hintText: 'What makes this option special?',
        ),
      ),
      TextField(
        controller: _guests,
        keyboardType: TextInputType.number,
        onSubmitted: (_) => _save(),
        decoration: InputDecoration(
          labelText: 'Guest count',
          errorText: _guestsError,
          helperText: 'Used to calculate all per-guest costs.',
          helperMaxLines: 2,
        ),
      ),
    ],
  );
}

/// One price field uses the same exchange rate for opening and saving.
class _MoneyEntry {
  _MoneyEntry(PlannerStore store, this.original)
    : currency = store.displayCurrencyCode,
      base = store.currencyCode,
      rate = store.displayRate,
      digits =
          NumberFormat.currency(name: store.displayCurrencyCode)
              .decimalDigits ??
          2;

  final String currency, base;
  final int digits;
  final double rate;
  final double? original;

  String get initial {
    if (original == null) return '';
    final amount = PlannerStore.convertForDisplay(original!, rate);
    return amount.toStringAsFixed(
      amount == amount.truncateToDouble() ? 0 : digits,
    );
  }

  String? get helper => currency == base
      ? null
      : 'Enter the price in $currency. Everafter converts it to $base for the budget.';

  ({double? amount, String? error}) read(String text) {
    final value = text.trim();
    final input = double.tryParse(value.replaceAll(',', ''));
    if (!RegExp(r'^(?:\d{1,3}(?:,\d{3})+|\d+)(?:\.\d+)?$').hasMatch(value) ||
        input == null ||
        !input.isFinite ||
        (value.contains('.') && value.split('.').last.length > digits)) {
      return (
        amount: null,
        error: digits == 0
            ? 'Enter a whole amount of zero or more.'
            : 'Enter zero or more, with up to $digits decimal places.',
      );
    }
    // A rounded view of an existing quote must never overwrite its original.
    if (original != null && input == double.tryParse(initial)) {
      return (amount: original, error: null);
    }
    final stored = input / rate;
    if (!stored.isFinite || stored > 10000000000) {
      return (amount: null, error: 'The maximum is 10,000,000,000 $base.');
    }
    // One cent of the original currency can be worth many units of the
    // selected currency. Keep the full conversion, including for small prices.
    return (amount: stored, error: null);
  }
}

const _categories = [
  'Venue',
  'Catering',
  'Flowers & decor',
  'Photography',
  'Entertainment',
  'Attire',
  'Stationery',
  'Transportation',
  'Lodging',
  'Taxes & fees',
  'Other',
];

class _ItemEditor extends StatefulWidget {
  const _ItemEditor({required this.original, required this.entry});
  final CostItem? original;
  final _MoneyEntry entry;
  @override
  State<_ItemEditor> createState() => _ItemEditorState();
}

class _ItemEditorState extends State<_ItemEditor> {
  late final _name = TextEditingController(text: widget.original?.name ?? '');
  late final _amount = TextEditingController(text: widget.entry.initial);
  late String _category = widget.original?.category ?? 'Venue';
  late bool _perGuest = widget.original?.perGuest ?? false;
  String? _nameError, _priceError;
  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    final result = widget.entry.read(_amount.text);
    final amount = result.amount;
    setState(() {
      _nameError = name.isEmpty ? 'Enter a name for this item.' : null;
      _priceError = result.error;
    });
    if (_nameError != null || amount == null) return;
    final original = widget.original;
    Navigator.pop(
      context,
      original?.copyWith(
            name: name,
            category: _category,
            amount: amount,
            perGuest: _perGuest,
            isExample:
                original.isExample &&
                amount == original.amount &&
                _perGuest == original.perGuest,
          ) ??
          CostItem(
            id: newId(),
            name: name,
            category: _category,
            amount: amount,
            perGuest: _perGuest,
          ),
    );
  }

  @override
  Widget build(BuildContext context) => _EditorFrame(
    title: widget.original == null ? 'New cost item' : 'Edit cost item',
    submit: widget.original == null ? 'Add cost item' : 'Save changes',
    onSave: _save,
    children: [
      PlannerTextField(
        controller: _name,
        autofocus: true,
        textInputAction: TextInputAction.next,
        decoration: InputDecoration(
          labelText: 'Item name',
          hintText: 'e.g. Reception dinner',
          errorText: _nameError,
        ),
      ),
      DropdownButtonFormField<String>(
        initialValue: _category,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Category'),
        items: [
          for (final cat in {..._categories, _category})
            DropdownMenuItem(value: cat, child: Text(cat)),
        ],
        onChanged: (v) {
          if (v != null) setState(() => _category = v);
        },
      ),
      if (widget.original?.selectedChoice case final active?)
        Text(
          'You’re editing the price for “${active.name}”. Your other quotes will stay the same.',
          style: const TextStyle(fontSize: 13, color: InkColors.muted),
        ),
      _PricingMode(
        perGuest: _perGuest,
        onChanged: (value) => setState(() => _perGuest = value),
      ),
      TextField(
        controller: _amount,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        onSubmitted: (_) => _save(),
        decoration: InputDecoration(
          labelText: _perGuest ? 'Price per guest' : 'Fixed amount',
          prefixText: '${widget.entry.currency}  ',
          hintText: '0',
          helperText: widget.entry.helper,
          helperMaxLines: 2,
          errorText: _priceError,
          errorMaxLines: 2,
        ),
      ),
    ],
  );
}

class _BudgetEditor extends StatefulWidget {
  const _BudgetEditor({required this.entry});
  final _MoneyEntry entry;
  @override
  State<_BudgetEditor> createState() => _BudgetEditorState();
}

class _BudgetEditorState extends State<_BudgetEditor> {
  late final _amount = TextEditingController(text: widget.entry.initial);
  String? _priceError;
  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  void _save() {
    final result = widget.entry.read(_amount.text);
    final amount = result.amount;
    if (amount == null) {
      setState(() => _priceError = result.error);
      return;
    }
    Navigator.pop(context, amount);
  }

  @override
  Widget build(BuildContext context) => _EditorFrame(
    title: 'Event budget target',
    submit: 'Save budget',
    onSave: _save,
    children: [
      const Text(
        'Each option is compared with this target.',
        style: TextStyle(color: InkColors.muted),
      ),
      TextField(
        controller: _amount,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        onSubmitted: (_) => _save(),
        decoration: InputDecoration(
          labelText: 'Budget target',
          prefixText: '${widget.entry.currency}  ',
          helperText: widget.entry.helper,
          helperMaxLines: 2,
          errorText: _priceError,
          errorMaxLines: 2,
        ),
      ),
    ],
  );
}
