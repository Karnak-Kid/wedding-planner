import 'dart:io';

import 'package:flutter/services.dart';

Future<File> _plan() async {
  final env = Platform.environment;
  late final String root;
  if (Platform.isAndroid || Platform.isIOS) {
    root = (await const MethodChannel('studio.everafter/storage')
        .invokeMethod<String>('directory'))!;
  } else if (Platform.isWindows) {
    root = env['APPDATA']!;
  } else if (Platform.isMacOS) {
    root = "${env['HOME']!}/Library/Application Support";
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
