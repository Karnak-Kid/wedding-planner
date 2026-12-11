import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart' show compute, visibleForTesting;
import 'package:image/image.dart' as img;

import 'venue_photo_data.dart';
import 'venue_photo_release.dart'
    if (dart.library.js_interop) 'venue_photo_release_web.dart';

const maxVenuePhotoInputBytes = 20 * 1024 * 1024;
const _maxSourcePixels = 50000000;
const _maxSourceEdge = 16384;
const _photoTypes = XTypeGroup(
  label: 'Venue images',
  extensions: ['jpg', 'jpeg', 'png'],
  mimeTypes: ['image/jpeg', 'image/png'],
  uniformTypeIdentifiers: ['public.jpeg', 'public.png'],
);

class VenuePhotoException implements Exception {
  const VenuePhotoException(this.message);
  final String message;
  @override
  String toString() => message;
}

const _unreadable = VenuePhotoException(
  'This image could not be read. Try a different JPEG or PNG.',
);
const _tooLarge = VenuePhotoException('Choose a JPEG or PNG of 20 MB or less.');

/// Prompts once for a local file. Cancellation leaves the plan untouched.
Future<Uint8List?> pickVenuePhoto() async {
  final XFile? file;
  try {
    file = await openFile(acceptedTypeGroups: const [_photoTypes]);
  } catch (_) {
    throw const VenuePhotoException(
      'The image picker could not open. Try again.',
    );
  }
  if (file == null) return null;
  try {
    return await readVenuePhotoFile(file);
  } finally {
    releasePickedPhoto(file.path);
  }
}

@visibleForTesting
Future<Uint8List> readVenuePhotoFile(XFile file) async {
  try {
    final length = await file.length();
    if (length > maxVenuePhotoInputBytes) throw _tooLarge;
    if (length <= 0) throw _unreadable;
    final data = BytesBuilder(copy: false);
    await for (final chunk in file.openRead(0, length)) {
      if (data.length + chunk.length > maxVenuePhotoInputBytes) throw _tooLarge;
      data.add(chunk);
    }
    return await encodeVenuePhoto(data.takeBytes());
  } on VenuePhotoException {
    rethrow;
  } catch (_) {
    throw _unreadable;
  }
}

/// Checks dimensions before passing compressed data to the engine. Only a
/// thumbnail-sized decoded frame is read back into Dart for JPEG encoding.
Future<Uint8List> encodeVenuePhoto(Uint8List bytes) async {
  if (bytes.length > maxVenuePhotoInputBytes) throw _tooLarge;
  ui.Codec? codec;
  ui.Image? frame;
  try {
    final (width, height) = _sourceSize(bytes);
    if (width < 1 || height < 1) throw _unreadable;
    if (width > _maxSourceEdge ||
        height > _maxSourceEdge ||
        width * height > _maxSourcePixels) {
      throw const VenuePhotoException(
        'This image is too large to open. Resize it to 50 megapixels or less, with each side at most 16,384 pixels.',
      );
    }
    final ratio = math.min(
      1.0,
      maxVenuePhotoDimension / math.max(width, height),
    );
    codec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: math.max(1, (width * ratio).round()),
      targetHeight: math.max(1, (height * ratio).round()),
      allowUpscaling: false,
    );
    frame = (await codec.getNextFrame()).image;
    if (math.max(frame.width, frame.height) > maxVenuePhotoDimension) {
      throw _unreadable;
    }
    final pixels = await frame.toByteData(
      format: ui.ImageByteFormat.rawStraightRgba,
    );
    if (pixels == null) throw _unreadable;
    return await compute(_encodeThumbnail, (pixels, frame.width, frame.height));
  } on VenuePhotoException {
    rethrow;
  } catch (_) {
    throw _unreadable;
  } finally {
    frame?.dispose();
    codec?.dispose();
  }
}

(int, int) _sourceSize(Uint8List bytes) {
  if (bytes.length >= 24 && img.PngDecoder().isValidFile(bytes)) {
    final view = ByteData.sublistView(bytes);
    if (view.getUint32(8) != 13 || view.getUint32(12) != 0x49484452) {
      throw _unreadable;
    }
    return (view.getUint32(16), view.getUint32(20));
  }
  if (bytes.length > 3 && bytes[0] == 0xff && bytes[1] == 0xd8) {
    final info = img.JpegDecoder().startDecode(bytes);
    if (info == null) throw _unreadable;
    // The engine decodes the pixels upright. Match the dimensions requested
    // from it to the displayed orientation, including rotated phone images.
    final o = img.decodeJpgExif(bytes)?.imageIfd.orientation ?? 1;
    return o >= 5 && o <= 8
        ? (info.height, info.width)
        : (info.width, info.height);
  }
  throw const VenuePhotoException(
    'Choose a JPEG (.jpg, .jpeg) or PNG (.png) image.',
  );
}

Uint8List _encodeThumbnail((ByteData, int, int) raw) {
  final (data, width, height) = raw;
  // Rebuild from pixels so filenames, EXIF GPS, and camera metadata are never
  // stored. The JPEG encoder composites straight alpha onto this background.
  var image = img.Image.fromBytes(
    width: width,
    height: height,
    numChannels: 4,
    bytes: data.buffer,
    bytesOffset: data.offsetInBytes,
    backgroundColor: img.ColorRgb8(255, 255, 255),
  );
  for (;;) {
    for (final quality in [84, 65]) {
      final jpeg = img.encodeJpg(
        image,
        quality: quality,
        chroma: img.JpegChroma.yuv420,
      );
      if (jpeg.length <= maxVenuePhotoBytes) return jpeg;
    }
    image = img.copyResize(
      image,
      width: math.max(1, (image.width * 0.75).floor()),
      height: math.max(1, (image.height * 0.75).floor()),
      interpolation: img.Interpolation.average,
    );
  }
}
