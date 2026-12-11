import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Offline English spelling and correction. The frequency list is bundled
/// with the app and is only loaded when a prose field is opened.
class WeddingSpelling implements SpellCheckService {
  const WeddingSpelling();
  static Future<Map<String, int>>? _loading;
  static Map<String, int>? _loaded;
  // Keep addresses together. Scan words within the remaining chunks using
  // Unicode boundaries so the English dictionary never sees half of a name.
  static final _chunks = RegExp(r'''[^\s,;()<>{}\[\]"“”«»]+''', unicode: true);
  static final _words = RegExp(
    r"[\p{L}\p{M}\p{N}_]+(?:['’][\p{L}\p{M}\p{N}_]+)*",
    unicode: true,
  );
  static final _englishWord = RegExp(r"^[A-Za-z]+(?:['’][A-Za-z]+)*$");
  static final _address = RegExp(
    r"^['‘]*(?:[a-z][a-z0-9+.-]*://|www\.|(?:[a-z0-9-]+\.)+[a-z]{2,}(?=[:/?#.'’!]|$))",
    caseSensitive: false,
  );
  static final _suggestionCache = <String, List<String>>{};
  static const _extras = {
    'everafter',
    'glasshouse',
    'seaside',
    'rsvp',
    'rsvps',
    'boutonniere',
    'boutonnieres',
    'bridesmaid',
    'bridesmaids',
    'groomsman',
    'groomsmen',
    'florals',
    'tablescape',
    'tablescapes',
    'centerpiece',
    'centerpieces',
    'centrepiece',
    'centrepieces',
    'photobooth',
    'officiant',
    'officiants',
    'vegan',
    'canape',
    'canapes',
    'corsages',
    'sangeet',
    'mehndi',
    'baraat',
    'chuppah',
    'mandap',
    'usd',
    'eur',
    'gbp',
  };
  static final _contraction = RegExp(r"('s|'re|'ve|'ll|'d|'m|n't)$");
  static const _common = {
    'teh': 'the',
    'recieve': 'receive',
    'weding': 'wedding',
    'wdding': 'wedding',
    'weddding': 'wedding',
    'caterng': 'catering',
    'seperate': 'separate',
    'definately': 'definitely',
    'accomodation': 'accommodation',
    'accomodations': 'accommodations',
    'occassion': 'occasion',
    'restaraunt': 'restaurant',
    'calender': 'calendar',
    'recpetion': 'reception',
    'tommorow': 'tomorrow',
    'guarentee': 'guarantee',
    'fotography': 'photography',
    'recomendation': 'recommendation',
    'wedensday': 'wednesday',
  };
  static Future<Map<String, int>> _dictionary() => _loading ??= rootBundle
      .loadString('assets/spelling/english.txt')
      .then((data) {
        final dict = <String, int>{};
        for (final line in data.split('\n')) {
          final sep = line.indexOf(' ');
          if (sep > 0) {
            dict[line.substring(0, sep)] =
                int.tryParse(line.substring(sep + 1).trim()) ?? 0;
          }
        }
        return _loaded = dict;
      });
  static bool _known(String word, Map<String, int> dict) {
    if (_common.containsKey(word)) return false;
    return _extras.contains(word) ||
        dict.containsKey(word) ||
        (_contraction.hasMatch(word) &&
            dict.containsKey(word.replaceFirst(_contraction, '')));
  }

  static List<String> _candidates(String word, Map<String, int> dict) {
    final cached = _suggestionCache[word];
    if (cached != null) return cached;
    final hits = <String>{};
    void check(String s) {
      if (!_common.containsKey(s) &&
          (dict.containsKey(s) || _extras.contains(s))) {
        hits.add(s);
      }
    }

    const alphabet = 'abcdefghijklmnopqrstuvwxyz';
    for (var i = 0; i <= word.length; i++) {
      final a = word.substring(0, i), b = word.substring(i);
      if (b.isNotEmpty) {
        check(a + b.substring(1));
        if (b.length >= 2) check(a + b[1] + b[0] + b.substring(2));
      }
      for (var c = 0; c < alphabet.length; c++) {
        check(a + alphabet[c] + b);
        if (b.isNotEmpty) check(a + alphabet[c] + b.substring(1));
      }
    }
    final sorted = hits.toList()
      ..sort((a, b) {
        final byUsage = (dict[b] ?? 0).compareTo(dict[a] ?? 0);
        return byUsage == 0 ? a.compareTo(b) : byUsage;
      });
    final preferred = _common[word];
    final out = {?preferred, ...sorted}.take(3).toList();
    if (_suggestionCache.length >= 500) {
      _suggestionCache.remove(_suggestionCache.keys.first);
    }
    return _suggestionCache[word] = out;
  }

  static Iterable<TextRange> _ranges(String text, {int? offset}) sync* {
    for (final chunk in _chunks.allMatches(text)) {
      if (offset != null) {
        if (chunk.start > offset) return;
        if (chunk.end <= offset) continue;
      }
      final segment = chunk.group(0)!;
      if (segment.contains('@') || _address.hasMatch(segment)) continue;
      for (final match in _words.allMatches(segment)) {
        final start = chunk.start + match.start, end = chunk.start + match.end;
        if (offset != null && (offset < start || offset >= end)) continue;
        if (end - start < 2 || end - start > 35) continue;
        final original = match.group(0)!;
        if (_englishWord.hasMatch(original) &&
            original != original.toUpperCase()) {
          yield TextRange(start: start, end: end);
        }
      }
    }
  }

  static SuggestionSpan? _suggest(
    String text,
    TextRange range,
    Map<String, int> dict,
  ) {
    final original = range.textInside(text);
    final word = original.toLowerCase().replaceAll('’', "'");
    if (_known(word, dict)) return null;
    final capitalize = original[0] != word[0];
    final suggestions = _candidates(word, dict)
        .map((s) {
          final styled = capitalize ? s[0].toUpperCase() + s.substring(1) : s;
          return original.contains('’') ? styled.replaceAll("'", '’') : styled;
        })
        .toList(growable: false);
    return SuggestionSpan(range, suggestions);
  }

  /// Finds a misspelling under [offset] without generating suggestions for
  /// other words. Offsets match Flutter's UTF-16 text selection offsets.
  /// A caret at the very end of the field targets the final character.
  Future<SuggestionSpan?> suggestionAt(String text, int offset) async {
    if (text.isEmpty || offset < 0 || offset > text.length) return null;
    final at = offset == text.length ? offset - 1 : offset;
    final range = _ranges(text, offset: at).firstOrNull;
    if (range == null) return null;
    return _suggest(text, range, _loaded ?? await _dictionary());
  }

  @override
  Future<List<SuggestionSpan>> fetchSpellCheckSuggestions(
    Locale locale,
    String text,
  ) async {
    if (text.isEmpty) return [];
    final dict = _loaded ?? await _dictionary();
    return [for (final range in _ranges(text)) ?_suggest(text, range, dict)];
  }
}
