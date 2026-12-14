import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';

Future<File> _plan() =>
    planFileFor(Platform.operatingSystem, Platform.environment);

@visibleForTesting
Future<File> planFileFor(String os, Map<String, String> env) async {
  late final String root;
  if (os == 'android' || os == 'ios' || os == 'macos') {
    // Ask the host for its app container. HOME can point outside the sandbox.
    const storage = MethodChannel('studio.everafter/storage');
    final directory = await storage.invokeMethod<String>('directory');
    if (directory == null || directory.isEmpty) {
      throw const FileSystemException('Missing application storage directory');
    }
    root = directory;
  } else if (os == 'windows') {
    root = env['APPDATA']!;
  } else {
    root = env['XDG_DATA_HOME']?.isNotEmpty == true
        ? env['XDG_DATA_HOME']!
        : "${env['HOME']!}/.local/share";
  }
  final dir = Directory('$root/Everafter');
  await dir.create(recursive: true);
  return File('${dir.path}/plan.json');
}

Future<String?> loadPlan() async {
  final file = await _plan();
  if (await file.exists()) return file.readAsString();
  return null;
}

Future<void> writePlan(String value) async {
  final file = await _plan();
  // Keep the current snapshot intact until the new file is fully written.
  final next = File('${file.path}.new');
  await next.writeAsString(value, flush: true);
  await next.rename(file.path);
}

/// Optional private setup left by the host owner in this Mac user’s app
/// container. Never load configuration from the app bundle or working folder.
Future<String?> readHostSetup() async {
  if (!Platform.isMacOS) return null;
  try {
    final root = (await _plan()).parent;
    final code = File('${root.path}/host-code.txt');
    if (await code.exists() && await code.length() < 4096) {
      return await code.readAsString();
    }
  } on FileSystemException {
    return null;
  } on FormatException {
    return null;
  }
  return null;
}
