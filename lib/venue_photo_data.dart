import 'dart:convert';

import 'package:image/image.dart' as img;

const maxVenuePhotoBytes = 96 * 1024;
const maxVenuePhotoDimension = 768;

/// Accept the compact, self-contained JPEG representation used in backups.
String? readVenuePhoto(Object? data) {
  if (data == null) return null;
  const invalid = FormatException('Invalid venue thumbnail');
  if (data is! String ||
      data.isEmpty ||
      data.length > ((maxVenuePhotoBytes + 2) ~/ 3) * 4) {
    throw invalid;
  }
  try {
    final bytes = base64Decode(data);
    if (bytes.length < 4 ||
        bytes.length > maxVenuePhotoBytes ||
        bytes[0] != 0xff ||
        bytes[1] != 0xd8 ||
        bytes[bytes.length - 2] != 0xff ||
        bytes.last != 0xd9 ||
        base64Encode(bytes) != data) {
      throw invalid;
    }
    final decoder = img.JpegDecoder(
      scale: 8,
      maxPixels: maxVenuePhotoDimension * maxVenuePhotoDimension,
    );
    final info = decoder.startDecode(bytes);
    if (info == null ||
        info.width < 1 ||
        info.height < 1 ||
        info.width > maxVenuePhotoDimension ||
        info.height > maxVenuePhotoDimension ||
        decoder.decodeFrame(0) == null) {
      throw invalid;
    }
  } catch (_) {
    // Avoid including image data in a parser or JSON error.
    throw invalid;
  }
  return data;
}
