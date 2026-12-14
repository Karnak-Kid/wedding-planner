import 'dart:collection';
import 'dart:convert';

import '../planner.dart';

/// Both snapshots must be kept until the editor chooses how to reconcile them.
class EventConflict implements Exception {
  const EventConflict();
}

/// Merge two versions of one event against the last revision both editors saw.
/// Inputs and output are single-event [PlannerStore.exportJson] snapshots.
/// Device credentials and membership never form part of a plan.
String mergeEventPlans({
  required String base,
  required String local,
  required String remote,
}) {
  try {
    final before = _decode(base);
    final mine = _decode(local);
    final theirs = _decode(remote);
    _checkCurrency(before, mine, theirs);
    _checkCurrency(before, theirs, mine);
    _checkNewGuestOrders(before, mine, theirs);

    // The first venue added to a blank plan is selected automatically. Keep
    // the server's selection when both people added a first venue offline.
    if ((before['options'] as List).isEmpty &&
        (mine['options'] as List).length == 1 &&
        (theirs['options'] as List).length == 1) {
      mine['selectedOptionId'] = theirs['selectedOptionId'];
    }
    final result = _merge(before, mine, theirs) as Json;
    final day = _wedding(result);
    if (day != null) day['title'] = result['weddingName'];

    // Validate cross-field invariants (e.g. start < end, active quote exists)
    // with the same model used when opening a saved event. Do not accept the
    // importer's fallback selection when an editor just deleted that venue.
    final plan = PlannerStore()..restore(jsonEncode(result), persist: false);
    if (plan.selectedOptionId != result['selectedOptionId']) {
      throw const EventConflict();
    }
    return plan.exportJson();
  } on FormatException {
    throw const EventConflict();
  } on TypeError {
    throw const EventConflict();
  } on StateError {
    throw const EventConflict();
  } on ArgumentError {
    throw const EventConflict();
  }
}

Json _decode(String snapshot) {
  final data = jsonDecode(snapshot) as Json;
  if (data['version'] != 1) throw const EventConflict();
  data.putIfAbsent('manualGuestOrder', () => <String>[]);
  // The calendar title mirrors the event name. Merge that field once so a
  // rename can coexist with the other editor adding or clearing the date.
  final day = _wedding(data);
  if (day != null && day.remove('title') != data['weddingName']) {
    throw const EventConflict();
  }
  return data;
}

Json? _wedding(Json data) {
  final event = (data['events'] as List)
      .cast<Json>()
      .where((row) => row['id'] == 'everafter-wedding-day')
      .firstOrNull;
  final date = data['weddingDate'];
  if (event == null && date == null) return null;
  if (event == null || date == null) throw const EventConflict();
  final start = DateTime.parse(event['start'] as String).toLocal();
  final day = DateTime.parse(date as String).toLocal();
  if (start.year != day.year ||
      start.month != day.month ||
      start.day != day.day) {
    throw const EventConflict();
  }
  return event;
}

// A budget, estimate or custom rate entered against the old base cannot be
// interpreted as an amount in another currency.
void _checkCurrency(Json base, Json changed, Json other) {
  if (base['currencyCode'] == changed['currencyCode'] ||
      changed['currencyCode'] == other['currencyCode']) {
    return;
  }
  for (final key in ['budget', 'options', 'customCurrencyRates']) {
    if (!_same(base[key], other[key])) throw const EventConflict();
  }
}

// Until the first drag the displayed list is alphabetical. A drag may
// therefore be a real reordering even if it matches the raw insertion order.
void _checkNewGuestOrders(Json base, Json local, Json remote) {
  final sides = (local['manualGuestOrder'] as List).toSet()
    ..retainAll(remote['manualGuestOrder'] as List)
    ..removeAll(base['manualGuestOrder'] as List);
  for (final side in sides) {
    Set<String> ids(Json plan) => {
      for (final row in (plan['guests'] as List).cast<Json>())
        if (row['side'] == side) row['id'] as String,
    };
    final a = ids(local), b = ids(remote);
    if (!_same(a.where(b.contains).toList(), b.where(a.contains).toList())) {
      throw const EventConflict();
    }
  }
}

const _absent = Object();

bool _same(Object? a, Object? b) {
  if (a == b) return true;
  if (a is List && b is List && a.length == b.length) {
    for (var i = 0; i < a.length; i++) {
      if (!_same(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is Json && b is Json && a.length == b.length) {
    return a.keys.every((key) => b.containsKey(key) && _same(a[key], b[key]));
  }
  return false;
}

Object? _field(Json map, String key) =>
    map.containsKey(key) ? map[key] : _absent;

Object? _merge(Object? base, Object? local, Object? remote, [String? key]) {
  if (_same(local, remote) || _same(remote, base)) return local;
  if (_same(local, base)) return remote;

  if (base is Json && local is Json && remote is Json) {
    return _mergeFields(base, local, remote);
  }
  if (base is List && local is List && remote is List) {
    if (key == 'favoriteCurrencies' || key == 'manualGuestOrder') {
      final old = base.cast<String>().toSet();
      final a = local.cast<String>().toSet();
      final b = remote.cast<String>().toSet();
      return [
        for (final id in {...b, ...a})
          if (!old.contains(id) || a.contains(id) && b.contains(id)) id,
      ];
    }
    return _mergeRecords(
      _index(base),
      _index(local),
      _index(remote),
      guests: key == 'guests',
    );
  }
  // Both editors saving a note will set a new timestamp, even if one edited
  // its title and the other edited its body.
  if (key == 'updated' && local is String && remote is String) {
    return DateTime.parse(local).isAfter(DateTime.parse(remote))
        ? local
        : remote;
  }

  // Includes delete-versus-edit and different additions under the same ID.
  throw const EventConflict();
}

Json _mergeFields(Json base, Json local, Json remote) {
  final quoted =
      base.containsKey('choices') &&
      local.containsKey('choices') &&
      remote.containsKey('choices');
  const price = ['amount', 'perGuest', 'isExample'];
  if (!quoted && base.containsKey('perGuest')) {
    // Never turn another person's fixed amount into a per-person estimate.
    (num, bool) rate(Json row) =>
        (row['amount'] as num, row['perGuest'] as bool);
    final old = rate(base), a = rate(local), b = rate(remote);
    if (a != b && a != old && b != old) throw const EventConflict();
  }

  final merged = <String, dynamic>{};
  for (final key in {...base.keys, ...remote.keys, ...local.keys}) {
    if (quoted && price.contains(key)) continue;
    final value = _merge(
      _field(base, key),
      _field(local, key),
      _field(remote, key),
      key,
    );
    if (!identical(value, _absent)) merged[key] = value;
  }
  if (quoted) {
    // Price fields on a quoted item are copies of the active quote. Compute
    // them after merging quote edits and changes of selection independently.
    final selected = (merged['choices'] as List).cast<Json>().singleWhere(
      (choice) => choice['id'] == merged['selectedChoiceId'],
    );
    for (final key in price) {
      if (selected.containsKey(key)) merged[key] = selected[key];
    }
  }
  return merged;
}

Map<String, Json> _index(List rows) {
  final result = {
    for (final row in rows.cast<Json>()) row['id'] as String: row,
  };
  if (result.length != rows.length) throw const EventConflict();
  return result;
}

List<Json> _mergeRecords(
  Map<String, Json> base,
  Map<String, Json> local,
  Map<String, Json> remote, {
  required bool guests,
}) {
  final rows = <String, Json>{};
  for (final id in {...remote.keys, ...local.keys}) {
    final row = _merge(_field(base, id), _field(local, id), _field(remote, id));
    if (!identical(row, _absent)) rows[id] = row as Json;
  }

  List<String> order([String? side]) {
    List<String> surviving(Map<String, Json> source) => [
      for (final id in source.keys)
        if (rows.containsKey(id) &&
            (side == null ||
                (source[id]!['side'] == side && rows[id]!['side'] == side)))
          id,
    ];
    return _mergeOrder(surviving(base), surviving(local), surviving(remote));
  }

  if (!guests) return [for (final id in order()) rows[id]!];
  // Guests on opposite sides have independent drag orders. Preserve the
  // interleaving of the two lists, just as PlannerStore.reorderGuest does.
  final queues = {
    for (final side in GuestSide.values)
      side.name: Queue<String>.of(order(side.name)),
  };
  return [
    for (final row in rows.values) rows[queues[row['side']]!.removeFirst()]!,
  ];
}

List<String> _mergeOrder(
  List<String> base,
  List<String> local,
  List<String> remote,
) {
  final common = local.toSet().intersection(remote.toSet());
  List<String> shared(List<String> ids) => ids.where(common.contains).toList();
  final old = shared(base), a = shared(local), b = shared(remote);
  if (!_same(a, b) && !_same(a, old) && !_same(b, old)) {
    throw const EventConflict();
  }
  final spine = _same(a, old) ? b : a;

  // Insertions stay before their next surviving neighbor. Append-only edits
  // remain at the end, even if a partner rearranged the existing records.
  final before = <String?, List<String>>{};
  for (final order in [remote, local]) {
    final pending = <String>[];
    for (final id in order) {
      if (common.contains(id)) {
        if (pending.isNotEmpty) {
          (before[id] ??= []).addAll(pending);
          pending.clear();
        }
      } else {
        pending.add(id);
      }
    }
    (before[null] ??= []).addAll(pending);
  }
  return [
    for (final id in spine) ...[...?before[id], id],
    ...?before[null],
  ];
}
