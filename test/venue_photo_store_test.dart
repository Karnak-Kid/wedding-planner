import 'dart:async';
import 'dart:convert';

import 'package:everafter/planner.dart';
import 'package:everafter/venue_photo_data.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

String _jpeg({int color = 128, int width = 3}) => base64Encode(
  img.encodeJpg(
    img.Image(width: width, height: 3)..setPixelRgb(0, 0, color, 20, 40),
  ),
);

void main() {
  test(
    'photos are optional, portable, and scoped to the chosen venue',
    () async {
      final store = PlannerStore.sample();
      final original = store.exportJson();
      expect(original, isNot(contains('photoBase64')));
      final id = store.options.first.id;
      final jpeg = _jpeg();
      final previous = store.options.first.toJson();
      expect(await store.setVenuePhoto(id, jpeg), isTrue);
      expect(store.options.first.photoBase64, jpeg);
      expect(store.options.first.toJson()..remove('photoBase64'), previous);
      expect(store.options.skip(1).every((o) => o.photoBase64 == null), isTrue);
      final reopened = PlannerStore()
        ..restore(store.exportJson(), persist: false);
      expect(reopened.exportJson(), store.exportJson());
      final option = reopened.options.first;
      reopened.saveOption(option.copyWith(name: 'Evening reception'));
      reopened.saveOption(reopened.options.first.copyWith(id: 'copy'));
      expect(reopened.options.last.photoBase64, jpeg);
      expect(reopened.options.first.photoBase64, jpeg);
      expect(await reopened.setVenuePhoto(id, null), isTrue);
      expect(
        reopened.options.first.toJson().containsKey('photoBase64'),
        isFalse,
      );
      expect(reopened.options.last.photoBase64, jpeg);
      await store.setVenuePhoto(id, null);
      expect(store.exportJson(), original);
    },
  );

  test('invalid photo data cannot replace an existing plan', () async {
    final store = PlannerStore.sample();
    final before = store.exportJson();
    final good = _jpeg();
    for (final invalid in <Object>[
      3,
      {},
      '',
      'not-an-image',
      base64Encode([0xff, 0xd8, 0xff, 0xd9]),
      good.substring(0, good.length - 4),
      'a' * (((maxVenuePhotoBytes + 2) ~/ 3) * 4 + 1),
      _jpeg(width: maxVenuePhotoDimension + 1),
    ]) {
      final backup = jsonDecode(before);
      backup['options'][0]['photoBase64'] = invalid;
      expect(() => store.restore(jsonEncode(backup)), throwsFormatException);
      expect(store.exportJson(), before);
    }
    await expectLater(
      store.setVenuePhoto(store.options.first.id, 'invalid'),
      throwsFormatException,
    );
    expect(store.exportJson(), before);
    expect(await store.setVenuePhoto('absent', good), isFalse);
  });

  test(
    'a rejected replacement leaves the saved photo and concurrent edits intact',
    () async {
      final original = _jpeg(color: 10), replacement = _jpeg(color: 240);
      final started = Completer<void>(), release = Completer<void>();
      String? disk;
      final store = PlannerStore.sample(
        writer: (snapshot) async {
          if (snapshot.contains(replacement)) {
            started.complete();
            await release.future;
            throw StateError('Insufficient space');
          }
          disk = snapshot;
        },
      );
      final id = store.options.first.id;
      await store.setVenuePhoto(id, original);
      final attempt = store.setVenuePhoto(id, replacement);
      await started.future;
      expect(store.options.first.photoBase64, original);
      store.saveOption(
        store.options.first.copyWith(description: 'Updated quote'),
      );
      store.toggleFavoriteCurrency('EUR');
      release.complete();
      expect(await attempt, isFalse);
      await store.saved;
      expect(store.storageError, isNull);
      expect(store.options.first.photoBase64, original);
      final reopened = PlannerStore()..restore(disk!, persist: false);
      expect(reopened.options.first.photoBase64, original);
      expect(reopened.options.first.description, 'Updated quote');
      expect(reopened.favoriteCurrencies, ['EUR']);
    },
  );

  test('typing while a photo saves cannot overwrite the new image', () async {
    final started = Completer<void>(), release = Completer<void>();
    String? disk;
    final store = PlannerStore.sample(
      writer: (snapshot) async {
        if (!started.isCompleted) {
          started.complete();
          await release.future;
        }
        disk = snapshot;
      },
    );
    final jpeg = _jpeg();
    final attempt = store.setVenuePhoto(store.options.first.id, jpeg);
    await started.future;
    store.saveOption(
      store.options.first.copyWith(description: 'Updated during import'),
    );
    release.complete();
    expect(await attempt, isTrue);
    await store.saved;
    final reopened = PlannerStore()..restore(disk!, persist: false);
    expect(reopened.options.first.photoBase64, jpeg);
    expect(reopened.options.first.description, 'Updated during import');
    expect(store.exportJson(), reopened.exportJson());
  });
}
