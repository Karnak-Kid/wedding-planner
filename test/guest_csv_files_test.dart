@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:everafter/guest.dart';
import 'package:everafter/guest_csv.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final platform in [
    TargetPlatform.windows,
    TargetPlatform.macOS,
    TargetPlatform.linux,
  ]) {
    test(
      'desktop CSV file round-trip and cancellation on ${platform.name}',
      () async {
        final dir = await Directory.systemTemp.createTemp(
          'everafter-guest-test-',
        );
        final file = File('${dir.path}/invitations.csv');
        addTearDown(() async {
          if (await file.exists()) await file.delete();
          await dir.delete();
        });
        debugDefaultTargetPlatformOverride = platform;
        const picker = MethodChannel('plugins.flutter.io/file_selector');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        addTearDown(() {
          debugDefaultTargetPlatformOverride = null;
          messenger.setMockMethodCallHandler(picker, null);
        });
        var canceled = true;
        messenger.setMockMethodCallHandler(picker, (call) async {
          if (canceled) return null;
          if (call.method == 'getSavePath') return file.path;
          if (call.method == 'openFile') return [file.path];
          throw UnsupportedError(call.method);
        });
        const guests = [
          WeddingGuest(
            id: 'x',
            name: 'نور, أبو',
            side: GuestSide.bride,
            additionalGuests: 2,
            starred: true,
          ),
          WeddingGuest(id: 'y', name: 'René', side: GuestSide.groom),
        ];
        expect(await exportGuestCsv(guests), isFalse);
        expect(await file.exists(), isFalse);
        expect(await pickGuestCsv(), isNull);
        canceled = false;
        expect(await exportGuestCsv(guests), isTrue);
        final bytes = await file.readAsBytes();
        expect(bytes, utf8.encode(encodeGuestCsv(guests)));
        final imported = await pickGuestCsv();
        expect(
          imported!.map((g) => (g.name, g.side, g.additionalGuests, g.starred)),
          guests.map((g) => (g.name, g.side, g.additionalGuests, g.starred)),
        );
        expect(imported.map((g) => g.id), isNot(contains('x')));
        await file.writeAsBytes([255, 254, 255]);
        await expectLater(
          pickGuestCsv(),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'message',
              contains('UTF-8'),
            ),
          ),
        );
      },
    );
  }
}
