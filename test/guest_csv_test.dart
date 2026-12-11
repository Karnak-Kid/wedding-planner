import 'dart:convert';

import 'package:everafter/guest.dart';
import 'package:everafter/guest_csv.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'exports names, sides, companions and likely attendance with quoted fields',
    () {
      const guests = [
        WeddingGuest(
          id: 'a',
          name: 'هدى, "نور"',
          side: GuestSide.bride,
          additionalGuests: 3,
          starred: true,
        ),
        WeddingGuest(id: 'b', name: 'Ana\r\nMaría', side: GuestSide.groom),
        WeddingGuest(
          id: 'c',
          name: 'Ana\r\nMaría',
          side: GuestSide.groom,
          additionalGuests: 1,
        ),
      ];
      final csv = encodeGuestCsv(guests);
      expect(utf8.encode(csv).take(3), [0xef, 0xbb, 0xbf]);
      expect(
        csv.split('\r\n').first,
        '\uFEFFname,side,additional_guests,likely_to_come',
      );
      expect(csv, contains('"هدى, ""نور""",bride,3,yes\r\n'));
      expect(csv, contains('"Ana\r\nMaría",groom,0,no\r\n'));
      final imported = decodeGuestCsv(csv);
      expect(
        imported.map((g) => (g.name, g.side, g.additionalGuests, g.starred)),
        guests.map((g) => (g.name, g.side, g.additionalGuests, g.starred)),
      );
      expect(imported.map((g) => g.id).toSet(), hasLength(3));
      expect(decodeGuestCsv(encodeGuestCsv([])), isEmpty);
    },
  );

  test(
    'reads likely attendance in a reordered column from spreadsheet values',
    () {
      final rows = decodeGuestCsv(
        ' SIDE, Likely To Come ,NAME\n'
        'groom, YeS ,A\n'
        'bride, NO ,B\n'
        'groom, TrUe ,C\n'
        'groom, fALSe ,D\n'
        'bride,1,E\n'
        'bride,0,F\n'
        'bride,  ,G',
      );
      expect(rows.map((row) => row.starred), [
        true,
        false,
        true,
        false,
        true,
        false,
        false,
      ]);
    },
  );

  test('spreadsheet formulas are literal and apostrophes are reversible', () {
    for (final name in [
      '=1+1',
      '+123',
      '-123',
      '@mention',
      '  =name',
      '\tword',
      '\nword',
      '＋123',
      "'=name",
      "'Abdul",
      "''A",
    ]) {
      final guest = WeddingGuest(
        id: '=formula',
        name: name,
        side: GuestSide.groom,
      );
      final csv = encodeGuestCsv([guest]);
      expect(csv, contains('"\'${name.replaceAll('"', '""')}"'));
      expect(csv, isNot(contains('=formula')));
      final decoded = decodeGuestCsv(csv).single;
      expect(
        (decoded.name, decoded.side, decoded.additionalGuests),
        (name, GuestSide.groom, 0),
      );
    }
  });

  test('reads hand-created lists, named columns in any order and optional fields', () {
    final rows = decodeGuestCsv(' Side ,Name\r\n BRIDE ,Same\n\nGroom,Same');
    expect(rows.map((r) => r.side), [GuestSide.bride, GuestSide.groom]);
    expect(rows.map((r) => r.headcount), [1, 1]);
    expect(rows.first.id, isNotEmpty);
    expect(rows.first.id, isNot(rows.last.id));
    final rowsWithExtras = decodeGuestCsv(
      'ID,Side,additional guests,Name,Note\rold-id,bride,+3,Jo,text\rold-id,groom,,Tess,',
    );
    expect(rowsWithExtras.map((r) => r.headcount), [4, 1]);
    expect(rowsWithExtras.map((r) => r.id), isNot(contains('old-id')));
    expect(rowsWithExtras.first.id, isNot(rowsWithExtras.last.id));
    expect(
      decodeGuestCsv(
        'name,side,additional_guests\na,groom,${WeddingGuest.maxAdditionalGuests}',
      ).single.additionalGuests,
      WeddingGuest.maxAdditionalGuests,
    );
  });

  test('invalid CSV is rejected with its physical line number', () {
    for (final (csv, message) in [
      ('', 'header'),
      ('side,id\r\n', 'Line 1'),
      ('name,name,side\nA,A,groom', 'Line 1'),
      ('name,side\n,groom', 'Line 2'),
      ('name,side\nA,unknown', 'line 2'),
      ('name,side\nA,bride,unknown', 'Line 2'),
      ('name,side\n"A\nA",bride\nB,unknown', 'line 4'),
      ('name,side\n"Unclosed,bride', 'line 2'),
      ('name,side\nNot"quoted,groom', 'Line 2'),
      ('name,side\n"Closed"bad,bride', 'Line 2'),
      for (final count in [
        '-1',
        '1.5',
        '1e3',
        '0x10',
        '++2',
        '${WeddingGuest.maxAdditionalGuests + 1}',
      ])
        ('name,side,additional_guests\nA,groom,$count', 'line 2'),
    ]) {
      expect(
        () => decodeGuestCsv(csv),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains(message),
          ),
        ),
      );
    }
  });

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    test(
      'sends UTF-8 bytes and reports native cancellation on ${platform.name}',
      () async {
        debugDefaultTargetPlatformOverride = platform;
        const channel = MethodChannel('studio.everafter/guest_csv');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        addTearDown(() {
          debugDefaultTargetPlatformOverride = null;
          messenger.setMockMethodCallHandler(channel, null);
        });
        const guests = [
          WeddingGuest(id: 'a', name: 'Zoë', side: GuestSide.bride),
        ];
        var confirmed = false;
        messenger.setMockMethodCallHandler(channel, (call) async {
          expect(call.method, 'save');
          expect(call.arguments, isA<Uint8List>());
          expect(utf8.decode(call.arguments as Uint8List), contains('Zoë'));
          return confirmed;
        });
        expect(await exportGuestCsv(guests), isFalse);
        confirmed = true;
        expect(await exportGuestCsv(guests), isTrue);
        messenger.setMockMethodCallHandler(channel, (call) async {
          throw PlatformException(code: 'save_failed');
        });
        await expectLater(
          exportGuestCsv(guests),
          throwsA(isA<PlatformException>()),
        );
      },
      testOn: 'vm',
    );
  }
}
