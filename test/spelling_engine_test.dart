import 'package:everafter/spelling.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const spelling = WeddingSpelling();
  const locale = Locale('en');

  test(
    'point lookup targets the exact occurrence and preserves its case',
    () async {
      const text = '💐 weding, Weding! weding';
      final ranges = await spelling.fetchSpellCheckSuggestions(locale, text);
      expect(ranges.map((s) => s.range.textInside(text)), [
        'weding',
        'Weding',
        'weding',
      ]);
      expect(ranges.map((s) => s.suggestions.first), [
        'wedding',
        'Wedding',
        'wedding',
      ]);
      for (final span in ranges) {
        for (final at in [span.range.start, span.range.end - 1]) {
          final hit = await spelling.suggestionAt(text, at);
          expect(hit?.range, span.range);
          expect(hit?.suggestions, span.suggestions);
        }
      }
      for (final outside in [
        -1,
        0,
        text.indexOf(','),
        text.indexOf('!'),
        text.indexOf(' '),
        text.length + 1,
      ]) {
        expect(await spelling.suggestionAt(text, outside), isNull);
      }
      expect(
        (await spelling.suggestionAt(text, text.length))?.range,
        ranges.last.range,
      );
      expect(await spelling.suggestionAt('weding ', 7), isNull);
    },
  );

  test('English checks skip addresses, mixed-script tokens and numbers', () async {
    const text =
        'Mail caterng@weding.example or visit HTTPS://weding.example/menu/caterng?x=teh. '
        'Try www.weding.test/menu or weding.example/recieve; Weding. '
        'Zoë jázzcafé cafe\u0301 frشرا RSVP weding001 menu_2 can’t colour favor.';
    final spans = await spelling.fetchSpellCheckSuggestions(locale, text);
    expect(spans.map((s) => s.range.textInside(text)), ['Weding']);
    for (final s in [
      'caterng@',
      'HTTPS',
      'www.',
      'recieve;',
      'jázz',
      'cafe',
      'frش',
      'RSVP',
      '001',
      'menu_2',
      'colour',
    ]) {
      expect(
        await spelling.suggestionAt(text, text.indexOf(s)),
        isNull,
        reason: s,
      );
    }
    expect(
      (await spelling.suggestionAt(
        text,
        text.indexOf('Weding'),
      ))?.suggestions.first,
      'Wedding',
    );
  });

  test(
    'an editable typo offers compact, deduplicated offline alternatives',
    () async {
      const text = 'Recieve flowers for the weding';
      final span = await spelling.suggestionAt(text, 1);
      expect(span?.suggestions.first, 'Receive');
      expect(span!.suggestions.length, lessThanOrEqualTo(3));
      expect(span.suggestions.toSet().length, span.suggestions.length);
      expect(
        await spelling.suggestionAt(text, text.indexOf('flowers')),
        isNull,
      );
      expect(await spelling.suggestionAt('', 0), isNull);
    },
  );
}
