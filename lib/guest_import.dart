part of 'planner.dart';

/// Pending rows with ambiguous matches are omitted from the projected totals
/// until the user chooses a guest for each one.
@immutable
class GuestImportPreview {
  const GuestImportPreview._({
    required this.guests,
    required this.added,
    required this.updated,
    required this.choices,
    required this.isResolved,
  });

  final List<WeddingGuest> guests;
  final int added, updated;
  final Map<int, List<WeddingGuest>> choices;
  final bool isResolved;
}

typedef _GuestKey = (String, GuestSide);
final _guestWhitespace = RegExp(r'\s+');

_GuestKey _guestKey(WeddingGuest guest) => (
  guest.name.trim().replaceAll(_guestWhitespace, ' ').toLowerCase(),
  guest.side,
);

GuestImportPreview _mergeGuestRows(
  Map<String, WeddingGuest> existing,
  List<WeddingGuest> rows,
  Iterable<String> incomingIds,
  Map<int, String?> matches,
) {
  final byKey = <_GuestKey, List<WeddingGuest>>{};
  for (final guest in existing.values) {
    (byKey[_guestKey(guest)] ??= []).add(guest);
  }
  final keys = rows.map(_guestKey).toList();
  final frequencies = <_GuestKey, int>{};
  for (final key in keys) {
    frequencies.update(key, (count) => count + 1, ifAbsent: () => 1);
  }
  final result = {...existing};
  final claimed = <String>{};
  final choices = <int, List<WeddingGuest>>{};
  final caseCandidates = <_GuestKey, List<WeddingGuest>>{};
  final reservedIds = {...existing.keys, ...incomingIds};
  var added = 0, updated = 0, isResolved = true;
  for (var i = 0; i < rows.length; i++) {
    final row = rows[i], key = keys[i];
    final candidates = byKey[key] ?? const <WeddingGuest>[];
    String? target;
    if (candidates.isNotEmpty) {
      if (candidates.length == 1 && frequencies[key] == 1) {
        target = candidates.single.id;
      } else {
        choices[i] = caseCandidates[key] ??= List.unmodifiable(candidates);
        if (!matches.containsKey(i)) {
          isResolved = false;
          continue;
        }
        target = matches[i]; // An explicit null means add a new guest.
        if (target != null &&
            (existing[target] == null || _guestKey(existing[target]!) != key)) {
          throw const FormatException(
            'Choose an existing guest with the same name and side.',
          );
        }
      }
    }
    String id;
    if (target != null) {
      if (!claimed.add(target)) {
        throw const FormatException(
          'Two CSV rows cannot update the same guest.',
        );
      }
      id = target;
      updated++;
    } else {
      // CSV rows have fresh local IDs. Even a colliding ID is never a match.
      id = row.id;
      if (result.containsKey(id)) {
        var n = 1;
        do {
          id = '${row.id}-${n++}';
        } while (!reservedIds.add(id));
      }
      added++;
    }
    final likely = row is GuestCsvRow ? row.likelyToCome : row.starred;
    result[id] = WeddingGuest(
      id: id,
      name: row.name,
      side: row.side,
      additionalGuests: row.additionalGuests,
      starred: likely ?? existing[target]?.starred ?? false,
    );
  }
  if (matches.keys.any((i) => !choices.containsKey(i))) {
    throw const FormatException(
      'The guest matching choices have changed. Review the import again.',
    );
  }
  return GuestImportPreview._(
    guests: List.unmodifiable(result.values),
    added: added,
    updated: updated,
    choices: Map.unmodifiable(choices),
    isResolved: isResolved,
  );
}
