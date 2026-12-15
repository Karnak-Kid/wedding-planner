import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';

import 'currencies.dart';
import 'guest.dart';
import 'venue_photo_data.dart';

export 'guest.dart';

part 'sample_plan.dart';
part 'guest_import.dart';

typedef Json = Map<String, dynamic>;
typedef PlanWriter = Future<void> Function(String snapshot);
final _random = Random.secure();
String newId() =>
    '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}-${_random.nextInt(1 << 30).toRadixString(36)}';

String _string(Json json, String key, {bool nonempty = false}) {
  final value = json[key];
  if (value is! String || (nonempty && value.trim().isEmpty)) {
    throw FormatException('Invalid $key');
  }
  return value;
}

double _amount(Json json, String key) {
  final value = json[key];
  if (value is! num || !value.isFinite || value < 0 || value > 10000000000) {
    throw FormatException('Invalid $key');
  }
  return value.toDouble();
}

List<T> _readList<T extends Identified>(
  Json json,
  String key,
  T Function(Json) read,
) {
  final values = (json[key] as List).map((v) => read(v as Json)).toList();
  if (values.map((v) => v.id).toSet().length != values.length) {
    throw FormatException('Duplicate IDs in $key');
  }
  return values;
}

abstract interface class Identified {
  String get id;
}

// Preserve exact cent arithmetic for ordinary prices without discarding
// fractions of a cent on a converted unit price before multiplication.
double _costTotal(double amount, bool perGuest, int guests) {
  if (!perGuest || guests == 1) return amount;
  final cents = (amount * 100).round();
  return cents / 100 == amount ? cents * guests / 100 : amount * guests;
}

/// One quoted price for a line item, in the plan's base currency.
@immutable
class CostChoice implements Identified {
  const CostChoice({
    required this.id,
    required this.name,
    required this.amount,
    required this.perGuest,
    this.isExample = false,
  });
  @override
  final String id;
  final String name;
  final double amount;
  final bool perGuest, isExample;

  double totalFor(int guests) => _costTotal(amount, perGuest, guests);

  CostChoice copyWith({
    String? id,
    String? name,
    double? amount,
    bool? perGuest,
    bool? isExample,
  }) => CostChoice(
    id: id ?? this.id,
    name: name ?? this.name,
    amount: amount ?? this.amount,
    perGuest: perGuest ?? this.perGuest,
    isExample: isExample ?? this.isExample,
  );

  Json toJson() => {
    'id': id,
    'name': name,
    'amount': amount,
    'perGuest': perGuest,
    if (isExample) 'isExample': true,
  };

  factory CostChoice.fromJson(Json j) {
    if (j['perGuest'] is! bool ||
        (j.containsKey('isExample') && j['isExample'] is! bool)) {
      throw const FormatException('Invalid price option');
    }
    return CostChoice(
      id: _string(j, 'id', nonempty: true),
      name: _string(j, 'name', nonempty: true),
      amount: _amount(j, 'amount'),
      perGuest: j['perGuest'] as bool,
      isExample: (j['isExample'] as bool?) ?? false,
    );
  }
}

@immutable
class CostItem implements Identified {
  const CostItem({
    required this.id,
    required this.name,
    required this.category,
    required this.amount,
    required this.perGuest,
    this.isExample = false,
  }) : choices = const [],
       selectedChoice = null;

  CostItem._quoted(
    this.id,
    this.name,
    this.category,
    this.choices,
    CostChoice selected,
  ) : selectedChoice = selected,
      amount = selected.amount,
      perGuest = selected.perGuest,
      isExample = selected.isExample;

  @override
  final String id;
  final String name, category;
  final double amount;
  final bool perGuest, isExample;
  final List<CostChoice> choices;
  final CostChoice? selectedChoice;
  String? get selectedChoiceId => selectedChoice?.id;
  double totalFor(int guests) => _costTotal(amount, perGuest, guests);

  CostItem withChoices(List<CostChoice> choices, String selectedId) {
    final frozen = List<CostChoice>.unmodifiable(choices);
    final seen = <String>{};
    CostChoice? selected;
    for (final choice in frozen) {
      if (choice.id.trim().isEmpty ||
          !seen.add(choice.id) ||
          choice.name.trim().isEmpty ||
          !choice.amount.isFinite ||
          choice.amount < 0 ||
          choice.amount > 10000000000) {
        throw ArgumentError('Invalid price option');
      }
      if (choice.id == selectedId) selected = choice;
    }
    if (selected == null) {
      throw ArgumentError('Select one of the price options');
    }
    return CostItem._quoted(id, name, category, frozen, selected);
  }

  CostItem selectChoice(String id) {
    if (id == selectedChoiceId) return this;
    final selected = choices.where((c) => c.id == id).firstOrNull;
    if (selected == null) throw ArgumentError('Unknown price option');
    return CostItem._quoted(this.id, name, category, choices, selected);
  }

  CostItem duplicate() {
    final copy = copyWith(id: newId());
    if (choices.isEmpty) return copy;
    final cloned = [for (final choice in choices) choice.copyWith(id: newId())];
    return copy.withChoices(
      cloned,
      cloned[choices.indexOf(selectedChoice!)].id,
    );
  }

  CostItem copyWith({
    String? id,
    String? name,
    String? category,
    double? amount,
    bool? perGuest,
    bool? isExample,
  }) {
    final itemId = id ?? this.id,
        label = name ?? this.name,
        group = category ?? this.category;
    final active = selectedChoice;
    if (active == null) {
      return CostItem(
        id: itemId,
        name: label,
        category: group,
        amount: amount ?? this.amount,
        perGuest: perGuest ?? this.perGuest,
        isExample: isExample ?? this.isExample,
      );
    }
    final copy = CostItem._quoted(itemId, label, group, choices, active);
    if (amount == null && perGuest == null && isExample == null) return copy;
    final changed = active.copyWith(
      amount: amount,
      perGuest: perGuest,
      isExample: isExample,
    );
    return copy.withChoices([
      for (final c in choices)
        if (c.id == active.id) changed else c,
    ], active.id);
  }

  Json toJson() => {
    'id': id,
    'name': name,
    'category': category,
    'amount': amount,
    'perGuest': perGuest,
    if (isExample) 'isExample': true,
    if (choices.isNotEmpty) ...{
      'choices': [for (final choice in choices) choice.toJson()],
      'selectedChoiceId': selectedChoiceId,
    },
  };
  factory CostItem.fromJson(Json j) {
    final item = CostItem(
      id: _string(j, 'id', nonempty: true),
      name: _string(j, 'name', nonempty: true),
      category: _string(j, 'category'),
      amount: _amount(j, 'amount'),
      perGuest: j['perGuest'] as bool,
      isExample: (j['isExample'] as bool?) ?? false,
    );
    if (!j.containsKey('choices') && !j.containsKey('selectedChoiceId')) {
      return item;
    }
    final raw = j['choices'];
    if (raw is! List || raw.any((v) => v is! Json)) {
      throw const FormatException('Invalid price options');
    }
    final selectedId = _string(j, 'selectedChoiceId', nonempty: true);
    try {
      final quoted = item.withChoices([
        for (final v in raw) CostChoice.fromJson(v as Json),
      ], selectedId);
      if (quoted.amount != item.amount ||
          quoted.perGuest != item.perGuest ||
          quoted.isExample != item.isExample) {
        throw const FormatException('Selected price differs from line item');
      }
      return quoted;
    } on ArgumentError {
      throw const FormatException('Invalid price options or selection');
    }
  }
}

@immutable
class BudgetOption implements Identified {
  const BudgetOption({
    required this.id,
    required this.name,
    required this.description,
    required this.guests,
    required this.items,
    this.photoBase64,
  });
  @override
  final String id;
  final String name, description;
  final String? photoBase64;
  final int guests;
  final List<CostItem> items;
  double get total {
    var cents = 0.0, converted = 0.0;
    for (final item in items) {
      final price = item.totalFor(guests);
      final wholeCents = (price * 100).roundToDouble();
      if (wholeCents / 100 == price) {
        cents += wholeCents;
      } else {
        converted += price;
      }
    }
    return cents / 100 + converted;
  }

  BudgetOption copyWith({
    String? id,
    String? name,
    String? description,
    int? guests,
    List<CostItem>? items,
    String? photoBase64,
    bool clearPhoto = false,
  }) => BudgetOption(
    id: id ?? this.id,
    name: name ?? this.name,
    description: description ?? this.description,
    guests: guests ?? this.guests,
    items: items ?? this.items,
    photoBase64: clearPhoto ? null : photoBase64 ?? this.photoBase64,
  );
  Json toJson() => {
    'id': id,
    'name': name,
    'description': description,
    'guests': guests,
    'items': items.map((i) => i.toJson()).toList(),
    if (photoBase64 != null) 'photoBase64': photoBase64,
  };
  factory BudgetOption.fromJson(Json j) {
    final guests = j['guests'] as int;
    if (guests < 0 || guests > 1000000) {
      throw const FormatException('Invalid guest count');
    }
    return BudgetOption(
      id: _string(j, 'id', nonempty: true),
      name: _string(j, 'name', nonempty: true),
      description: _string(j, 'description'),
      guests: guests,
      items: _readList(j, 'items', CostItem.fromJson),
      photoBase64: readVenuePhoto(j['photoBase64']),
    );
  }
}

enum EventRepeat { none, daily, weekly, monthly }

@immutable
class PlannerEvent implements Identified {
  const PlannerEvent({
    required this.id,
    required this.title,
    required this.start,
    required this.end,
    required this.allDay,
    required this.description,
    this.repeat = EventRepeat.none,
    this.repeatUntil,
  });
  @override
  final String id;
  final String title, description;
  final DateTime start, end;
  final bool allDay;
  final EventRepeat repeat;

  /// Inclusive local date of the last permitted occurrence start.
  final DateTime? repeatUntil;
  static const _unchanged = Object();
  PlannerEvent copyWith({
    String? id,
    String? title,
    String? description,
    DateTime? start,
    DateTime? end,
    bool? allDay,
    EventRepeat? repeat,
    Object? repeatUntil = _unchanged,
  }) => PlannerEvent(
    id: id ?? this.id,
    title: title ?? this.title,
    description: description ?? this.description,
    start: start ?? this.start,
    end: end ?? this.end,
    allDay: allDay ?? this.allDay,
    repeat: repeat ?? this.repeat,
    repeatUntil: identical(repeatUntil, _unchanged)
        ? this.repeatUntil
        : repeatUntil as DateTime?,
  );
  Json toJson() => {
    'id': id,
    'title': title,
    'description': description,
    'start': start.toIso8601String(),
    'end': end.toIso8601String(),
    'allDay': allDay,
    if (repeat != EventRepeat.none) 'repeat': repeat.name,
    if (repeatUntil != null) 'repeatUntil': repeatUntil!.toIso8601String(),
  };
  factory PlannerEvent.fromJson(Json j) {
    final start = DateTime.parse(j['start']).toLocal(),
        end = DateTime.parse(j['end']).toLocal();
    if (!end.isAfter(start)) {
      throw const FormatException('Event must end after it starts');
    }
    final repeat = EventRepeat.values
        .where((v) => v.name == (j['repeat'] ?? 'none'))
        .firstOrNull;
    if (repeat == null) throw const FormatException('Unknown event repeat');
    final until = j['repeatUntil'] == null
        ? null
        : DateTime.parse(j['repeatUntil'] as String).toLocal();
    final last = until == null
        ? null
        : DateTime(until.year, until.month, until.day);
    if (last != null &&
        (repeat == EventRepeat.none ||
            last.isBefore(DateTime(start.year, start.month, start.day)))) {
      throw const FormatException('Invalid series end date');
    }
    return PlannerEvent(
      id: _string(j, 'id', nonempty: true),
      title: _string(j, 'title', nonempty: true),
      description: _string(j, 'description'),
      start: start,
      end: end,
      allDay: j['allDay'] as bool,
      repeat: repeat,
      repeatUntil: last,
    );
  }
}

@immutable
class PlannerTask implements Identified {
  const PlannerTask({
    required this.id,
    required this.title,
    required this.due,
    required this.done,
    required this.notes,
  });
  @override
  final String id;
  final String title, notes;
  final DateTime? due;
  final bool done;
  static const _unchanged = Object();
  PlannerTask copyWith({
    String? id,
    String? title,
    String? notes,
    Object? due = _unchanged,
    bool? done,
  }) => PlannerTask(
    id: id ?? this.id,
    title: title ?? this.title,
    notes: notes ?? this.notes,
    due: identical(due, _unchanged) ? this.due : due as DateTime?,
    done: done ?? this.done,
  );
  Json toJson() => {
    'id': id,
    'title': title,
    'notes': notes,
    'due': due?.toIso8601String(),
    'done': done,
  };
  factory PlannerTask.fromJson(Json j) => PlannerTask(
    id: _string(j, 'id', nonempty: true),
    title: _string(j, 'title', nonempty: true),
    notes: _string(j, 'notes'),
    due: j['due'] == null ? null : DateTime.parse(j['due']).toLocal(),
    done: j['done'] as bool,
  );
}

@immutable
class PlannerNote implements Identified {
  const PlannerNote({
    required this.id,
    required this.title,
    required this.body,
    required this.updated,
  });
  @override
  final String id;
  final String title, body;
  final DateTime updated;
  PlannerNote copyWith({
    String? id,
    String? title,
    String? body,
    DateTime? updated,
  }) => PlannerNote(
    id: id ?? this.id,
    title: title ?? this.title,
    body: body ?? this.body,
    updated: updated ?? this.updated,
  );
  Json toJson() => {
    'id': id,
    'title': title,
    'body': body,
    'updated': updated.toIso8601String(),
  };
  factory PlannerNote.fromJson(Json j) => PlannerNote(
    id: _string(j, 'id', nonempty: true),
    title: _string(j, 'title', nonempty: true),
    body: _string(j, 'body'),
    updated: DateTime.parse(j['updated']).toLocal(),
  );
}

class PlannerStore extends ChangeNotifier {
  PlannerStore({this._writer});
  factory PlannerStore.sample({PlanWriter? writer, DateTime? today}) =>
      _seed(PlannerStore(writer: writer), today ?? DateTime.now());
  final PlanWriter? _writer;
  List<BudgetOption> _options = [];
  List<PlannerEvent> _events = [];
  List<PlannerTask> _tasks = [];
  List<PlannerNote> _notes = [];
  Map<String, WeddingGuest> _guests = {};
  // A customized side follows its records' order in the saved guest array.
  // Without this flag older plans keep their familiar alphabetical display.
  Set<GuestSide> _manualGuestOrder = {};
  List<BudgetOption> get options => List.unmodifiable(_options);
  List<PlannerEvent> get events => List.unmodifiable(_events);
  List<PlannerTask> get tasks => List.unmodifiable(_tasks);
  List<PlannerNote> get notes => List.unmodifiable(_notes);
  List<WeddingGuest> get guests => List.unmodifiable(_guests.values);
  List<WeddingGuest> orderedGuests(GuestSide side) {
    final result = _guests.values.where((guest) => guest.side == side).toList();
    if (!_manualGuestOrder.contains(side)) {
      result.sort(
        (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      );
    }
    return List.unmodifiable(result);
  }

  List<WeddingGuest> get guestsForExport => List.unmodifiable([
    for (final side in GuestSide.values) ...orderedGuests(side),
  ]);
  int guestCount(GuestSide side) => _guests.values.fold(
    0,
    (count, guest) => count + (guest.side == side ? guest.headcount : 0),
  );
  int get totalGuestCount =>
      _guests.values.fold(0, (count, guest) => count + guest.headcount);
  int get likelyGuestCount => _guests.values.fold(
    0,
    (count, guest) => count + (guest.starred ? guest.headcount : 0),
  );
  String? selectedOptionId;
  double budget = 30000;
  // All budget amounts and item prices stay denominated in this currency.
  String _baseCurrency = 'USD';
  String get currencyCode => _baseCurrency;
  String _displayCurrency = 'USD';
  String get displayCurrencyCode => _displayCurrency;
  Set<String> _favorites = {};
  Map<String, double> _customRates = {};
  List<String> get favoriteCurrencies => List.unmodifiable(_favorites);
  DateTime? weddingDate;
  String weddingName = 'Our wedding';
  String? storageError;
  bool saving = false;
  Future<void> _writes = Future.value();
  Future<void> get saved => _writes;
  int _revision = 0;
  BudgetOption? get selectedOption =>
      _options.where((v) => v.id == selectedOptionId).firstOrNull;
  static final _currencyPattern = RegExp(r'^[A-Z]{3}$');
  static bool validExchangeRate(num value) =>
      value.isFinite && value >= 1e-9 && value <= 1e9;

  // A legacy backup can contain a base currency outside the bundled catalog.
  static bool _supportedCurrency(String base, String code) =>
      code == base || currencyNames.containsKey(code);

  static double? _referenceRate(String base, String target) {
    if (base == target) return 1;
    final from = currencyUsdRates[base], to = currencyUsdRates[target];
    if (from == null || to == null) return null;
    final result = to / from;
    return validExchangeRate(result) ? result : null;
  }

  /// Units of [code] per one stored currency unit.
  double? rateFor(String code) =>
      _customRates[code] ?? _referenceRate(_baseCurrency, code);
  bool hasCustomRate(String code) => _customRates.containsKey(code);
  double get displayRate => rateFor(_displayCurrency)!;

  // Undo floating point noise around whole amounts, e.g. 9999.999999999998
  // after converting a price to the event currency and back.
  static double convertForDisplay(num stored, double rate) {
    final amount = stored * rate;
    final whole = amount.roundToDouble();
    return (amount - whole).abs() <= amount.abs() * 1e-15 ? whole : amount;
  }

  double toDisplay(num stored) => convertForDisplay(stored, displayRate);
  double toBase(num displayed) => displayed / displayRate;

  double remainingBudget(double total) {
    final difference = budget - total;
    return difference.abs() <= budget * 1e-15 ? 0 : difference;
  }

  String money(num value) {
    final converted = toDisplay(value);
    return NumberFormat.simpleCurrency(
      locale: 'en_US',
      name: displayCurrencyCode,
      // Keep whole totals compact. Otherwise use the currency's minor units.
      decimalDigits: converted == converted.truncateToDouble() ? 0 : null,
    ).format(converted);
  }

  void toggleFavoriteCurrency(String code) {
    if (!_supportedCurrency(_baseCurrency, code)) {
      throw ArgumentError.value(code, 'code', 'Unrecognized currency');
    }
    if (!_favorites.remove(code)) _favorites.add(code);
    _changed();
  }

  void selectDisplayCurrency(String code, {double? rate}) {
    if (!_supportedCurrency(_baseCurrency, code)) {
      throw ArgumentError.value(code, 'code', 'Unrecognized currency');
    }
    if (rate != null &&
        (!validExchangeRate(rate) || (code == _baseCurrency && rate != 1))) {
      throw ArgumentError.value(rate, 'rate', 'Invalid exchange rate');
    }
    if (rate == null && rateFor(code) == null) {
      throw StateError('Enter an exchange rate for $_baseCurrency to $code.');
    }
    final changesRate =
        rate != null && code != _baseCurrency && _customRates[code] != rate;
    if (!changesRate && _displayCurrency == code) return;
    if (changesRate) _customRates[code] = rate;
    _displayCurrency = code;
    _changed();
  }

  void resetRate(String code) {
    if (_customRates.remove(code) == null) return;
    if (code == _displayCurrency && rateFor(code) == null) {
      _displayCurrency = _baseCurrency;
    }
    _changed();
  }

  void setBudget(double value, String currency) {
    if (!value.isFinite || value < 0 || value > 10000000000) {
      throw ArgumentError.value(value, 'value', 'Invalid budget amount');
    }
    if (!_currencyPattern.hasMatch(currency)) {
      throw ArgumentError.value(currency, 'currency', 'Invalid currency');
    }
    if (currency != _baseCurrency) {
      // Compatibility for callers of the old base-currency setter. Custom
      // rates belong to the previous base, so they cannot be carried across.
      _customRates.clear();
      _baseCurrency = _displayCurrency = currency;
      _favorites.removeWhere((code) => !_supportedCurrency(currency, code));
    }
    budget = value;
    _changed();
  }

  static const _weddingEventId = 'everafter-wedding-day';
  void setWedding(String name, DateTime? date) {
    weddingName = name;
    weddingDate = date;
    if (date == null) {
      _events.removeWhere((e) => e.id == _weddingEventId);
    } else {
      final prev = _events.where((e) => e.id == _weddingEventId).firstOrNull;
      final start = DateTime(date.year, date.month, date.day);
      if (prev == null ||
          prev.title != name ||
          DateTime(prev.start.year, prev.start.month, prev.start.day) !=
              start) {
        _upsert(
          _events,
          PlannerEvent(
            id: _weddingEventId,
            title: name,
            start: start,
            end: DateTime(date.year, date.month, date.day + 1),
            allDay: true,
            description: prev?.description ?? '',
          ),
        );
      }
    }
    _changed();
  }

  void selectOption(String id) {
    if (id != selectedOptionId && _options.any((e) => e.id == id)) {
      selectedOptionId = id;
      _changed();
    }
  }

  // Resolve both ends against the latest list. A remote insertion during a
  // drag must never turn an old screen index into a move of a different row.
  static bool _moveRelative<T extends Identified>(
    List<T> rows,
    String id,
    String anchor,
    bool after,
  ) {
    if (id == anchor) return false;
    final from = rows.indexWhere((row) => row.id == id);
    final target = rows.indexWhere((row) => row.id == anchor);
    if (from < 0 || target < 0) return false;
    final to = target + (after ? 1 : 0) - (from < target ? 1 : 0);
    if (from == to) return false;
    rows.insert(to, rows.removeAt(from));
    return true;
  }

  bool reorderOption(
    String id, {
    required String relativeToId,
    required bool after,
  }) {
    if (!_moveRelative(_options, id, relativeToId, after)) return false;
    _changed();
    return true;
  }

  bool reorderItem(
    String optionId,
    String id, {
    required String relativeToId,
    required bool after,
  }) {
    final index = _options.indexWhere((option) => option.id == optionId);
    if (index < 0) return false;
    final option = _options[index];
    final items = option.items.toList();
    if (!_moveRelative(items, id, relativeToId, after)) return false;
    _options[index] = option.copyWith(items: List.unmodifiable(items));
    _changed();
    return true;
  }

  /// Duplicate next to the original or append to another option. Resolve
  /// both IDs again in case a shared event changed while the menu was open.
  CostItem? copyItem(String optionId, String itemId, {String? toOptionId}) {
    final source = _options.where((v) => v.id == optionId).firstOrNull;
    if (source == null) return null;
    final index = source.items.indexWhere((item) => item.id == itemId);
    if (index < 0) return null;
    final target = toOptionId == null || toOptionId == optionId
        ? source
        : _options.where((v) => v.id == toOptionId).firstOrNull;
    if (target == null) return null;

    final copy = source.items[index].duplicate();
    final items = target.items.toList();
    items.insert(target.id == optionId ? index + 1 : items.length, copy);
    saveOption(target.copyWith(items: items));
    return copy;
  }

  void _upsert<T extends Identified>(List<T> list, T value) {
    final i = list.indexWhere((v) => v.id == value.id);
    if (i < 0) {
      list.add(value);
    } else {
      list[i] = value;
    }
  }

  void saveOption(BudgetOption value) {
    // Ordinary cost edits retain an already validated image.
    if (value.photoBase64 != null &&
        _options.where((v) => v.id == value.id).firstOrNull?.photoBase64 !=
            value.photoBase64) {
      readVenuePhoto(value.photoBase64);
    }
    _upsert(_options, value.copyWith(items: List.unmodifiable(value.items)));
    selectedOptionId ??= value.id;
    _changed();
  }

  /// Changes just this thumbnail, once its snapshot fits in local storage.
  /// Writes are serialized with other changes, including edits during I/O.
  Future<bool> setVenuePhoto(String optionId, String? photoBase64) async {
    readVenuePhoto(photoBase64);
    final planOptions = _options;
    int findOption() => identical(_options, planOptions)
        ? _options.indexWhere((v) => v.id == optionId)
        : -1;
    if (findOption() < 0) return false;
    BudgetOption updated(BudgetOption old) =>
        old.copyWith(photoBase64: photoBase64, clearPhoto: photoBase64 == null);
    final writer = _writer;
    if (writer == null) {
      final i = findOption();
      _options[i] = updated(_options[i]);
      notifyListeners();
      return true;
    }
    return _queueWrite(() async {
      final i = findOption();
      if (i < 0) return false;
      final draft = [..._options];
      draft[i] = updated(draft[i]);
      // Leave the previous image visible until the write succeeds.
      await writer(_exportJson(draft));
      final current = findOption();
      if (current < 0) return false;
      _options[current] = updated(_options[current]);
      return true;
    }, keepCurrentOnFailure: true);
  }

  void deleteOption(String id) {
    _options.removeWhere((v) => v.id == id);
    if (selectedOptionId == id) selectedOptionId = _options.firstOrNull?.id;
    _changed();
  }

  void saveEvent(PlannerEvent value) {
    _upsert(_events, value);
    if (value.id == _weddingEventId) {
      weddingName = value.title;
      weddingDate = DateTime(
        value.start.year,
        value.start.month,
        value.start.day,
      );
    }
    _changed();
  }

  void deleteEvent(String id) {
    _events.removeWhere((v) => v.id == id);
    if (id == _weddingEventId) weddingDate = null;
    _changed();
  }

  void saveTask(PlannerTask value) {
    _upsert(_tasks, value);
    _changed();
  }

  void deleteTask(String id) {
    _tasks.removeWhere((v) => v.id == id);
    _changed();
  }

  void saveNote(PlannerNote value) {
    _upsert(_notes, value);
    _changed();
  }

  void deleteNote(String id) {
    _notes.removeWhere((v) => v.id == id);
    _changed();
  }

  void saveGuest(WeddingGuest guest) {
    guest.validate();
    _putGuest(guest);
    _changed();
  }

  void setGuestStarred(String id, bool starred) {
    final guest = _guests[id];
    if (guest == null || guest.starred == starred) return;
    _guests[id] = guest.copyWith(starred: starred);
    _changed();
  }

  void _putGuest(WeddingGuest guest) {
    final previous = _guests[guest.id];
    if (previous != null &&
        previous.side != guest.side &&
        _manualGuestOrder.contains(guest.side)) {
      // A guest newly joining this side goes after its existing guests.
      _guests.remove(guest.id);
    }
    _guests[guest.id] = guest;
  }

  /// Moves a guest relative to another visible guest on the same side.
  /// ID anchors also work when a search hides some intervening names.
  bool reorderGuest(
    String id, {
    required String relativeToId,
    required bool after,
  }) {
    final moved = _guests[id], anchor = _guests[relativeToId];
    if (moved == null ||
        anchor == null ||
        moved.side != anchor.side ||
        id == relativeToId) {
      return false;
    }
    final rows = orderedGuests(moved.side).toList();
    final from = rows.indexWhere((r) => r.id == id);
    rows.removeAt(from);
    final to = rows.indexWhere((r) => r.id == relativeToId) + (after ? 1 : 0);
    if (from == to) return false;
    rows.insert(to, moved);

    // Replace only this side's slots. The other side retains its sequence,
    // including same-name guests, and each guest keeps their identity.
    final next = <String, WeddingGuest>{};
    var i = 0;
    for (final old in _guests.values) {
      final guest = old.side == moved.side ? rows[i++] : old;
      next[guest.id] = guest;
    }
    _guests = next;
    _manualGuestOrder.add(moved.side);
    _changed();
    return true;
  }

  void removeGuest(String id) {
    if (_guests.remove(id) != null) _changed();
  }

  GuestImportPreview previewGuestImport(
    List<WeddingGuest> rows, {
    bool replace = false,
    Map<int, String?> matches = const {},
  }) {
    final incoming = _indexGuests(rows);
    if (!replace) return _mergeGuestRows(_guests, rows, incoming.keys, matches);
    return GuestImportPreview._(
      guests: List.unmodifiable(rows.map((g) => g.copyWith())),
      added: rows.length,
      updated: 0,
      choices: const {},
      isResolved: true,
    );
  }

  /// Match by name and side and validate all decisions before writing the list.
  void importGuests(
    List<WeddingGuest> rows, {
    bool replace = false,
    Map<int, String?> matches = const {},
  }) {
    final preview = previewGuestImport(
      rows,
      replace: replace,
      matches: matches,
    );
    if (!preview.isResolved) {
      throw const FormatException(
        'Choose matches for guests who share a name and side.',
      );
    }
    if (!replace && rows.isEmpty) return;
    _guests = {for (final guest in preview.guests) guest.id: guest};
    if (replace) _manualGuestOrder = {for (final guest in rows) guest.side};
    _changed();
  }

  static Map<String, WeddingGuest> _indexGuests(Iterable<WeddingGuest> guests) {
    final result = <String, WeddingGuest>{};
    for (final guest in guests) {
      guest.validate();
      if (result.containsKey(guest.id)) {
        throw const FormatException('Duplicate guest ID');
      }
      result[guest.id] = guest;
    }
    return result;
  }

  static Map<String, WeddingGuest> _readGuests(Json json) {
    // Backups from before guest lists have no entry for this collection.
    if (!json.containsKey('guests')) return {};
    final raw = json['guests'];
    if (raw is! List || raw.any((row) => row is! Json)) {
      throw const FormatException('Invalid guest list');
    }
    return _indexGuests(raw.cast<Json>().map(WeddingGuest.fromJson));
  }

  void retrySave() => _changed();
  void _changed() {
    final writer = _writer;
    if (writer == null) {
      notifyListeners();
      return;
    }
    _queueWrite(() async {
      // Snapshot at execution so a preceding photo transaction is included.
      await writer(exportJson());
      return true;
    });
  }

  Future<bool> _queueWrite(
    Future<bool> Function() write, {
    bool keepCurrentOnFailure = false,
  }) {
    final rev = ++_revision;
    saving = true;
    final done = _writes.then((_) async {
      try {
        final success = await write();
        if (success) storageError = null;
        return success;
      } catch (_) {
        // A rejected photo or import leaves the plan untouched. Its caller
        // reports the error without clearing any prior save warning.
        if (!keepCurrentOnFailure) {
          storageError = 'Changes could not be saved on this device.';
        }
        return false;
      } finally {
        if (rev == _revision) saving = false;
        notifyListeners();
      }
    });
    _writes = done.then<void>((_) {});
    notifyListeners();
    return done;
  }

  String exportJson({bool pretty = false}) =>
      _exportJson(_options, indent: pretty ? '  ' : null);

  /// Separate this device's view from the event before sending or merging it.
  /// Backups and the private library still contain both.
  static Json takeView(Json plan) => {
    // The original unit stays with shared amounts. Local conversion rates
    // are meaningful only while the event still uses that same unit.
    'currencyCode': plan['currencyCode'],
    'customCurrencyRates': plan.remove('customCurrencyRates'),
    'selectedOptionId': plan.remove('selectedOptionId'),
    'displayCurrencyCode': plan.remove('displayCurrencyCode'),
    'favoriteCurrencies': plan.remove('favoriteCurrencies'),
  };

  /// Reattach the device's view after an edit or full plan replacement.
  static String withView(Json content, Json view) {
    final options = (content['options'] as List).cast<Json>();
    final selected = view['selectedOptionId'];
    final base = content['currencyCode'] as String;
    final display = view['displayCurrencyCode'];
    final rates = base == view['currencyCode']
        ? view['customCurrencyRates'] as Json? ?? const <String, dynamic>{}
        : const <String, dynamic>{};
    final canDisplay =
        display is String &&
        _supportedCurrency(base, display) &&
        (rates[display] ?? _referenceRate(base, display)) != null;
    return jsonEncode({
      ...content,
      'customCurrencyRates': rates,
      'selectedOptionId': options.any((v) => v['id'] == selected)
          ? selected
          : options.firstOrNull?['id'],
      'displayCurrencyCode': canDisplay ? display : base,
      'favoriteCurrencies': [
        for (final code in (view['favoriteCurrencies'] as List? ?? const []))
          if (code is String && _supportedCurrency(base, code)) code,
      ],
    });
  }

  /// A file from another device may exceed the storage available here.
  /// Apply a reviewed backup only once its complete write has succeeded.
  Future<bool> replaceWithBackup(PlannerStore reviewed) async {
    final snapshot = reviewed.exportJson();
    final writer = _writer;
    if (writer == null) {
      restore(snapshot, persist: false);
      return true;
    }
    return _queueWrite(() async {
      await writer(snapshot);
      restore(snapshot, persist: false);
      return true;
    }, keepCurrentOnFailure: true);
  }

  String _exportJson(List<BudgetOption> options, {String? indent}) =>
      JsonEncoder.withIndent(indent).convert({
        'version': 1,
        'budget': budget,
        'currencyCode': currencyCode,
        'weddingName': weddingName,
        'weddingDate': weddingDate?.toIso8601String(),
        'options': options.map((v) => v.toJson()).toList(),
        'events': _events.map((v) => v.toJson()).toList(),
        'tasks': _tasks.map((v) => v.toJson()).toList(),
        'notes': _notes.map((v) => v.toJson()).toList(),
        'guests': _guests.values.map((guest) => guest.toJson()).toList(),
        if (_manualGuestOrder.isNotEmpty)
          'manualGuestOrder': [
            for (final side in GuestSide.values)
              if (_manualGuestOrder.contains(side)) side.name,
          ],
        'customCurrencyRates': _customRates,
        'selectedOptionId': selectedOptionId,
        'displayCurrencyCode': _displayCurrency,
        'favoriteCurrencies': favoriteCurrencies,
      });
  void restore(String snapshot, {bool persist = true}) {
    // Parse the entire backup before replacing the user's open plan.
    final j = jsonDecode(snapshot) as Json;
    if (j['version'] != 1) {
      throw const FormatException('Unsupported backup version');
    }
    final opts = _readList(j, 'options', BudgetOption.fromJson),
        evs = _readList(j, 'events', PlannerEvent.fromJson),
        ts = _readList(j, 'tasks', PlannerTask.fromJson),
        ns = _readList(j, 'notes', PlannerNote.fromJson);
    final guestList = _readGuests(j);
    final manualOrder = <GuestSide>{};
    if (j.containsKey('manualGuestOrder')) {
      final raw = j['manualGuestOrder'];
      if (raw is! List) throw const FormatException('Invalid guest order');
      for (final name in raw) {
        final side = GuestSide.values.where((s) => s.name == name).firstOrNull;
        if (side == null || !manualOrder.add(side)) {
          throw const FormatException('Invalid guest order');
        }
      }
    }
    final target = _amount(j, 'budget'),
        cur = _string(j, 'currencyCode'),
        name = _string(j, 'weddingName', nonempty: true);
    if (!_currencyPattern.hasMatch(cur)) {
      throw const FormatException('Invalid currency');
    }
    final display = j.containsKey('displayCurrencyCode')
        ? _string(j, 'displayCurrencyCode')
        : cur;
    final favorites = <String>{};
    if (j.containsKey('favoriteCurrencies')) {
      final raw = j['favoriteCurrencies'];
      if (raw is! List) {
        throw const FormatException('Invalid favorite currencies');
      }
      for (final code in raw) {
        if (code is! String || !_supportedCurrency(cur, code)) {
          throw const FormatException('Invalid favorite currency');
        }
        favorites.add(code);
      }
    }
    final rates = <String, double>{};
    if (j.containsKey('customCurrencyRates')) {
      final raw = j['customCurrencyRates'];
      if (raw is! Json) {
        throw const FormatException('Invalid custom currency rates');
      }
      for (final entry in raw.entries) {
        final rate = entry.value;
        if (!_supportedCurrency(cur, entry.key) ||
            entry.key == cur ||
            rate is! num ||
            !validExchangeRate(rate)) {
          throw const FormatException('Invalid custom currency rate');
        }
        rates[entry.key] = rate.toDouble();
      }
    }
    if (!_supportedCurrency(cur, display) ||
        (rates[display] ?? _referenceRate(cur, display)) == null) {
      throw const FormatException('Missing exchange rate for display currency');
    }
    final date = j['weddingDate'] == null
        ? null
        : DateTime.parse(j['weddingDate']).toLocal();
    _options = opts;
    _events = evs;
    _tasks = ts;
    _notes = ns;
    _guests = guestList;
    _manualGuestOrder = manualOrder;
    budget = target;
    _baseCurrency = cur;
    _displayCurrency = display;
    _favorites = favorites;
    _customRates = rates;
    weddingName = name;
    weddingDate = date;
    selectedOptionId = opts.any((v) => v.id == j['selectedOptionId'])
        ? j['selectedOptionId'] as String
        : opts.firstOrNull?.id;
    if (persist) {
      _changed();
    } else {
      notifyListeners();
    }
  }
}
