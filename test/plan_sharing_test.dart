import 'dart:async';
import 'dart:convert';

import 'package:everafter/planner.dart';
import 'package:everafter/settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

Future<void> _openSettings(
  WidgetTester tester,
  PlannerStore store, {
  Future<String?> Function()? pickFile,
  Future<bool> Function(String)? exportFile,
  Size size = const Size(1100, 900),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showPlannerSettings(
              context,
              store,
              pickFile: pickFile ?? () async => fail('Unexpected import'),
              exportFile: exportFile ?? (_) async => fail('Unexpected export'),
            ),
            child: const Text('Open settings'),
          ),
        ),
      ),
    ),
  );
  await _tap(tester, 'Open settings');
}

Future<void> _tap(WidgetTester tester, String label) async {
  final control = find.text(label);
  await tester.ensureVisible(control);
  await tester.tap(control);
  await tester.pumpAndSettle();
}

PlannerStore _partnerPlan() {
  final date = DateTime(2027, 4, 16);
  return PlannerStore.sample(today: date)
    ..setWedding('Mona & Émile', date)
    ..selectDisplayCurrency('EGP', rate: 50)
    ..toggleFavoriteCurrency('EGP')
    ..saveGuest(
      const WeddingGuest(
        id: 'guest-1',
        name: 'ليلى',
        side: GuestSide.bride,
        additionalGuests: 2,
        starred: true,
      ),
    )
    ..saveNote(
      PlannerNote(
        id: 'flowers-note',
        title: 'Fleurs',
        body: 'Réserver les pivoines.\nاتصلي غدًا',
        updated: date,
      ),
    );
}

void main() {
  testWidgets('phone exports the complete plan through settings', (
    tester,
  ) async {
    final store = _partnerPlan();
    final jpeg = base64Encode(img.encodeJpg(img.Image(width: 2, height: 2)));
    await store.setVenuePhoto(store.selectedOptionId!, jpeg);
    final exported = <String>[];
    await _openSettings(
      tester,
      store,
      size: const Size(390, 820),
      exportFile: (snapshot) async {
        exported.add(snapshot);
        return true;
      },
    );
    await _tap(tester, 'Export plan file');
    expect(
      exported.single,
      const JsonEncoder.withIndent('  ')
          .convert(jsonDecode(store.exportJson())),
    );
    final copy = PlannerStore()..restore(exported.single, persist: false);
    expect(copy.weddingName, 'Mona & Émile');
    expect(copy.guests.single.name, 'ليلى');
    expect(copy.likelyGuestCount, 3);
    expect(copy.notes.last.body, store.notes.last.body);
    expect(copy.selectedOption!.photoBase64, jpeg);
    expect(copy.selectedOption!.total, store.selectedOption!.total);
    expect(copy.events.length, store.events.length);
    expect(copy.tasks.length, store.tasks.length);
    expect(copy.favoriteCurrencies, ['EGP']);
    expect(find.textContaining('JSON file to your partner'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('draft name and date require confirmation before export', (
    tester,
  ) async {
    final store = _partnerPlan(), exported = <String>[];
    final before = store.exportJson();
    await _openSettings(
      tester,
      store,
      exportFile: (snapshot) async {
        exported.add(snapshot);
        return true;
      },
    );
    await tester.enterText(find.byType(EditableText), 'New wedding name');
    await tester.tap(find.byTooltip('Clear wedding date'));
    await tester.pumpAndSettle();
    await _tap(tester, 'Export plan file');
    expect(find.text('Include your settings changes?'), findsOneWidget);
    expect(store.exportJson(), before);
    expect(exported, isEmpty);
    await _tap(tester, 'Cancel');
    expect(store.exportJson(), before);
    expect(exported, isEmpty);
    await _tap(tester, 'Export plan file');
    await _tap(tester, 'Save and export');
    final copy = PlannerStore()..restore(exported.single, persist: false);
    expect(copy.weddingName, 'New wedding name');
    expect(copy.weddingDate, isNull);
    expect(copy.exportJson(), store.exportJson());
  });

  testWidgets(
    'import previews the partner plan before replacing the saved copy',
    (tester) async {
      final incoming = _partnerPlan(),
          original = PlannerStore()..setWedding('Local wedding', null);
      final before = original.exportJson(), writes = <String>[];
      var disk = before;
      final commit = Completer<void>();
      final local = PlannerStore(
        writer: (snapshot) async {
          writes.add(snapshot);
          await commit.future;
          disk = snapshot;
        },
      )..restore(before, persist: false);
      await _openSettings(
        tester,
        local,
        size: const Size(390, 820),
        pickFile: () async => incoming.exportJson(),
      );
      await _tap(tester, 'Import plan file');
      expect(find.textContaining('“Mona & Émile”'), findsOneWidget);
      expect(find.textContaining('3 people'), findsOneWidget);
      expect(
        find.textContaining('${incoming.options.length} venue options'),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('Cancel'));
      await tester.pumpAndSettle();
      expect(local.exportJson(), before);
      expect(writes, isEmpty);
      await _tap(tester, 'Import plan file');
      expect(local.exportJson(), before);
      expect(writes, isEmpty);
      await tester.ensureVisible(find.text('Replace plan'));
      await tester.tap(find.text('Replace plan'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(writes, [incoming.exportJson()]);
      expect(local.exportJson(), before);
      expect(disk, before);
      commit.complete();
      await tester.pumpAndSettle();
      final reopened = PlannerStore()..restore(disk, persist: false);
      expect(reopened.exportJson(), incoming.exportJson());
      expect(local.exportJson(), reopened.exportJson());
      expect(find.text('Planner settings'), findsNothing);
      expect(find.text('Plan imported.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'picker cancellation, invalid JSON and newer files preserve the plan',
    (tester) async {
      final store = _partnerPlan(), before = store.exportJson();
      final newer = jsonDecode(before) as Map<String, dynamic>;
      newer['version'] = 999;
      final picks = <String?>[null, '{broken', jsonEncode(newer)];
      final exports = <String>[];
      await _openSettings(
        tester,
        store,
        pickFile: () async => picks.removeAt(0),
        exportFile: (snapshot) async {
          exports.add(snapshot);
          return false;
        },
      );
      await _tap(tester, 'Export plan file');
      expect(jsonDecode(exports.single), jsonDecode(before));
      expect(find.textContaining('JSON file to your partner'), findsNothing);
      await _tap(tester, 'Import plan file');
      expect(find.text('Replace plan'), findsNothing);
      expect(
        find.textContaining('not a supported Everafter plan'),
        findsNothing,
      );
      for (var i = 0; i < 2; i++) {
        await _tap(tester, 'Import plan file');
        expect(
          find.textContaining('not a supported Everafter plan'),
          findsOneWidget,
        );
        expect(find.text('Replace plan'), findsNothing);
        expect(store.exportJson(), before);
      }
      expect(picks, isEmpty);
    },
  );

  testWidgets(
    'a failed local write preserves the saved plan and allows a retry',
    (tester) async {
      final original = _partnerPlan();
      final incoming = PlannerStore()..setWedding('Replacement', null);
      var disk = original.exportJson();
      var reject = true;
      final local = PlannerStore(
        writer: (snapshot) async {
          if (reject) throw StateError('Storage full');
          disk = snapshot;
        },
      )..restore(disk, persist: false);
      await _openSettings(
        tester,
        local,
        pickFile: () async => incoming.exportJson(),
      );
      await _tap(tester, 'Import plan file');
      await _tap(tester, 'Replace plan');
      expect(
        find.textContaining('Couldn’t save the imported plan'),
        findsOneWidget,
      );
      expect(local.exportJson(), original.exportJson());
      expect(disk, original.exportJson());
      reject = false;
      await _tap(tester, 'Import plan file');
      await _tap(tester, 'Replace plan');
      expect(disk, incoming.exportJson());
      expect(local.exportJson(), disk);
    },
  );
}
