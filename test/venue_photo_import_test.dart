import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:everafter/venue_photo_data.dart';
import 'package:everafter/venue_photo_import.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('reads a PNG and flattens transparency onto white', () async {
    final source = img.Image(width: 60, height: 30, numChannels: 4);
    source.setPixelRgba(0, 0, 127, 55, 30, 0);
    final bytes = await readVenuePhotoFile(
      XFile.fromData(img.encodePng(source)),
    );
    expect(readVenuePhoto(base64Encode(bytes)), isNotNull);
    final result = img.decodeJpg(bytes)!;
    expect([result.width, result.height], [60, 30]);
    expect(result.getPixel(0, 0).g, greaterThan(245));
  });

  test(
    'JPEG orientation is baked into the thumbnail and EXIF is removed',
    () async {
      final source = img.Image(width: 48, height: 32);
      img.fillRect(
        source,
        x1: 0,
        y1: 0,
        x2: 23,
        y2: 31,
        color: img.ColorRgb8(255, 0, 0),
      );
      source.exif.imageIfd.orientation = 6;
      final bytes = await encodeVenuePhoto(img.encodeJpg(source));
      expect(
        img.decodeJpgExif(bytes)?.imageIfd.hasOrientation ?? false,
        isFalse,
      );
      final result = img.decodeJpg(bytes)!;
      expect([result.width, result.height], [32, 48]);
      expect(result.getPixel(16, 8).r, greaterThan(200));
      expect(result.getPixel(16, 40).r, lessThan(40));
    },
  );

  test('a noisy large source stays within both thumbnail limits', () async {
    final source = img.Image(width: 1330, height: 900);
    final rng = Random(21);
    for (final pixel in source) {
      pixel.setRgb(rng.nextInt(256), rng.nextInt(256), rng.nextInt(256));
    }
    final bytes = await encodeVenuePhoto(img.encodeJpg(source));
    expect(bytes.length, lessThanOrEqualTo(maxVenuePhotoBytes));
    final info = img.JpegDecoder().startDecode(bytes)!;
    expect(info.width, lessThanOrEqualTo(maxVenuePhotoDimension));
    expect(info.width / info.height, closeTo(1330 / 900, 0.02));
  });

  test(
    'unreadable, oversized and excessive-dimension images have useful errors',
    () async {
      final raw = img.encodePng(img.Image(width: 4, height: 6));
      final huge = Uint8List.fromList(raw);
      ByteData.sublistView(huge).setUint32(16, 80000);
      for (final (bytes, message) in [
        (Uint8List.fromList([1, 2, 3]), 'Choose a JPEG'),
        (Uint8List.fromList([255, 216, 0, 0]), 'could not be read'),
        (Uint8List(maxVenuePhotoInputBytes + 1), '20 MB'),
        (huge, 'Resize'),
      ]) {
        await expectLater(
          encodeVenuePhoto(bytes),
          throwsA(
            isA<VenuePhotoException>().having(
              (e) => e.message,
              'message',
              contains(message),
            ),
          ),
        );
      }
    },
  );
}
