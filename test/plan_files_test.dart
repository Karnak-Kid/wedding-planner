@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:everafter/plan_files.dart';
import 'package:everafter/planner.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const picker = MethodChannel('plugins.flutter.io/file_selector');
  const mobileExport = MethodChannel('studio.everafter/plan_file');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final filename = RegExp(r'^everafter-plan-\d{4}-\d{2}-\d{2}\.json$');
  final sample = PlannerStore.sample()
    ..setWedding('حفل ليلى 💐 & Zoë', DateTime(2028, 5, 3));
  final snapshot = sample.exportJson(pretty: true);

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    messenger.setMockMethodCallHandler(picker, null);
    messenger.setMockMethodCallHandler(mobileExport, null);
  });

  for (final platform in [
    TargetPlatform.linux,
    TargetPlatform.windows,
    TargetPlatform.macOS,
  ]) {
    test(
      'plan files on ${platform.name} preserve the complete snapshot and handle cancellations',
      () async {
        debugDefaultTargetPlatformOverride = platform;
        final dir = await Directory.systemTemp.createTemp(
          'everafter-plan-files-',
        );
        final file = File('${dir.path}/plan.json');
        addTearDown(() async {
          if (await file.exists()) await file.delete();
          await dir.delete();
        });
        bool cancel = true;
        messenger.setMockMethodCallHandler(picker, (call) async {
          switch (call.method) {
            case 'getSavePath':
              expect(call.arguments['suggestedName'], matches(filename));
              return cancel ? null : file.path;
            case 'openFile':
              expect(call.arguments['multiple'], isFalse);
              return cancel ? null : [file.path];
            default:
              throw UnsupportedError(call.method);
          }
        });
        expect(await exportPlanFile(snapshot), isFalse);
        expect(await file.exists(), isFalse);
        expect(await pickPlanFile(), isNull);
        cancel = false;
        expect(await exportPlanFile(snapshot), isTrue);
        expect(await file.readAsBytes(), utf8.encode(snapshot));
        final contents = await pickPlanFile();
        expect(contents, snapshot);
        final restored = PlannerStore()..restore(contents!, persist: false);
        expect(jsonDecode(restored.exportJson()), jsonDecode(snapshot));
        await file.writeAsBytes([0xff, 0xfe]);
        await expectLater(pickPlanFile(), throwsA(isA<FormatException>()));
      },
    );
  }

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    test(
      'plan export on ${platform.name} supplies the name and exact bytes to the document picker',
      () async {
        debugDefaultTargetPlatformOverride = platform;
        var chosen = false;
        messenger.setMockMethodCallHandler(mobileExport, (call) async {
          expect(call.method, 'save');
          expect(call.arguments['name'], matches(filename));
          expect(call.arguments['bytes'], utf8.encode(snapshot));
          return chosen;
        });
        expect(await exportPlanFile(snapshot), isFalse);
        chosen = true;
        expect(await exportPlanFile(snapshot), isTrue);
        messenger.setMockMethodCallHandler(mobileExport, (_) async {
          throw PlatformException(code: 'save_failed');
        });
        await expectLater(
          exportPlanFile(snapshot),
          throwsA(isA<PlatformException>()),
        );
      },
    );
  }
}
