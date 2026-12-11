import 'dart:async';
import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'venue_photo_release.dart'
    if (dart.library.js_interop) 'venue_photo_release_web.dart'
    as object_urls;

const _type = XTypeGroup(
  label: 'Everafter plan (.json)',
  extensions: ['json'],
  mimeTypes: ['application/json'],
  uniformTypeIdentifiers: ['public.json'],
);
const _mobile = MethodChannel('studio.everafter/plan_file');

/// Returns the selected snapshot without changing the open plan. The caller
/// validates its schema and asks for confirmation before restoring it.
Future<String?> pickPlanFile() async {
  final file = await openFile(acceptedTypeGroups: const [_type]);
  if (file == null) return null;
  try {
    return utf8.decode(await file.readAsBytes());
  } on FormatException {
    throw const FormatException('The plan file must contain UTF-8 JSON.');
  } finally {
    if (kIsWeb) object_urls.releasePickedPhoto(file.path);
  }
}

/// Writes the existing, versioned snapshot unchanged, including embedded photos.
/// False means a native picker was canceled. On web, true means the download
/// was started; browsers do not report whether the user kept the file.
Future<bool> exportPlanFile(String snapshot) async {
  final name =
      'everafter-plan-${DateTime.now().toIso8601String().split('T').first}.json';
  final bytes = utf8.encode(snapshot);
  if (!kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS)) {
    return await _mobile.invokeMethod<bool>('save', {
          'name': name,
          'bytes': bytes,
        }) ??
        false;
  }
  if (kIsWeb) {
    final file = XFile.fromData(
      bytes,
      mimeType: 'application/json',
      name: name,
    );
    try {
      await file.saveTo(name);
    } finally {
      // Give Safari time to consume the blob after starting the download.
      Timer(
        const Duration(seconds: 30),
        () => object_urls.releasePickedPhoto(file.path),
      );
    }
    return true;
  }
  final location = await getSaveLocation(
    suggestedName: name,
    acceptedTypeGroups: const [_type],
  );
  if (location == null) return false;
  await XFile.fromData(
    bytes,
    mimeType: 'application/json',
    name: name,
  ).saveTo(location.path);
  return true;
}
