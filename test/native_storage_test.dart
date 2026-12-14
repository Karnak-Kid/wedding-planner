@TestOn('vm')
library;

import 'dart:io';

import 'package:everafter/storage/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const storage = MethodChannel('studio.everafter/storage');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory temp;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('everafter-storage-');
  });
  tearDown(() async {
    messenger.setMockMethodCallHandler(storage, null);
    await temp.delete(recursive: true);
  });

  for (final os in ['macos', 'ios', 'android']) {
    test('$os reopens the plan in the host app container', () async {
      final root = '${temp.path}/Application Support';
      messenger.setMockMethodCallHandler(storage, (call) async {
        expect(call.method, 'directory');
        return root;
      });
      final file = await planFileFor(os, {'HOME': temp.path});
      expect(file.path, '$root/Everafter/plan.json');
      await file.writeAsString('{"weddingName":"Zoë"}');
      final reopened = await planFileFor(os, {});
      expect(await reopened.readAsString(), '{"weddingName":"Zoë"}');
    });
  }

  test(
    'a missing container never opens a different copy of the plan',
    () async {
      messenger.setMockMethodCallHandler(storage, (_) async => '');
      await expectLater(
        planFileFor('macos', {'HOME': temp.path}),
        throwsA(isA<FileSystemException>()),
      );
      expect(await temp.list().isEmpty, isTrue);
    },
  );

  test('Windows and Linux keep their existing plan locations', () async {
    final env = {
      'APPDATA': '${temp.path}/Roaming',
      'XDG_DATA_HOME': '${temp.path}/data',
      'HOME': temp.path,
    };
    final windows = await planFileFor('windows', env);
    expect(windows.path, '${temp.path}/Roaming/Everafter/plan.json');
    final linux = await planFileFor('linux', env);
    expect(linux.path, '${temp.path}/data/Everafter/plan.json');
    final fallback = await planFileFor('linux', {'HOME': temp.path});
    expect(fallback.path, '${temp.path}/.local/share/Everafter/plan.json');
  });
}
