// Opt in with flutter test tool/check_cloud_test.dart on the host owner's Mac.
// These clients use memory only. No real app library is read.
import 'dart:io';

import 'package:everafter/events/event_book.dart';
import 'package:everafter/planner.dart';
import 'package:flutter_test/flutter_test.dart';

Future<EventBook> device({String? setup}) async {
  final book = await EventBook.open(
    raw: PlannerStore().exportJson(),
    write: (_) async {},
    ownerSetup: setup,
  );
  addTearDown(book.dispose);
  return book;
}

Future<void> until(bool Function() ready) async {
  for (var attempt = 0; attempt < 200; attempt++) {
    if (ready()) return;
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  fail('Timed out waiting for the other device.');
}

void main() {
  test('Cloud sharing between independent app clients', () async {
    final file = File(
      '${Platform.environment['HOME']}/.everafter-cloud/host-code.txt',
    );
    final owner = await device(setup: await file.readAsString());
    final editor = await device();
    final third = await device();
    expect(owner.hasHost, isTrue);
    expect(editor.hasHost, isFalse);
    await owner.create(name: 'Temporary cloud test', budget: 50);
    await owner.share(device: 'Test owner');
    try {
      final invite = await owner.invite();
      await editor.join(code: invite.code, device: 'Test editor');
      await until(
        () => owner.activeNow?.length == 2 && editor.activeNow?.length == 2,
      );
      expect(owner.activeNow!.singleWhere((m) => !m.owner).name, 'Test editor');
      expect(editor.activeNow!.singleWhere((m) => m.owner).name, 'Test owner');
      editor.visible(false);
      await until(() => owner.activeNow?.length == 1);
      expect(editor.activeNow, isNull);
      editor.visible(true);
      await until(() => owner.activeNow?.length == 2);
      expect(editor.active.store.budget, 50);
      await expectLater(
        third.join(code: invite.code, device: 'Test third device'),
        throwsA(isA<EventFailure>().having((e) => e.status, 'status', 410)),
      );
      expect(third.active.shared, isFalse);
      editor.active.store.setBudget(175, 'USD');
      await until(() => owner.active.store.budget == 175);
      owner.active.store.saveNote(
        PlannerNote(
          id: 'test',
          title: 'Test',
          body: 'Round trip',
          updated: DateTime.now(),
        ),
      );
      await until(() => editor.active.store.notes.isNotEmpty);
      expect(editor.active.store.notes.single.body, 'Round trip');
      final members = (await owner.people()).members;
      await owner.revoke(members.singleWhere((m) => !m.owner).id);
      await until(() => editor.active.status == EventSync.denied);
      await until(() => owner.activeNow?.length == 1);
      expect(editor.activeNow, isNull);
    } finally {
      await owner.stopSharing();
    }
    expect(owner.active.shared, isFalse);
  }, timeout: const Timeout(Duration(minutes: 2)));
}
