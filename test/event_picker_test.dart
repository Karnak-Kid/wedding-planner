import 'dart:convert';

import 'package:everafter/design.dart';
import 'package:everafter/events/event_book.dart';
import 'package:everafter/events/event_picker.dart';
import 'package:everafter/planner.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _platforms = TargetPlatformVariant({
  TargetPlatform.macOS,
  TargetPlatform.iOS,
  TargetPlatform.android,
});

Future<void> _tap(WidgetTester tester, Finder control) async {
  // Finish any scrolling requested by the just-focused text field.
  await tester.pumpAndSettle();
  await tester.ensureVisible(control.last);
  await tester.pumpAndSettle();
  await tester.tap(control.last);
  await tester.pumpAndSettle();
}

Future<void> _open(
  WidgetTester tester,
  EventBook book, {
  bool sharing = false,
}) async {
  final desktop = defaultTargetPlatform == TargetPlatform.macOS;
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = desktop
      ? const Size(1200, 800)
      : const Size(320, 640);
  addTearDown(tester.view.reset);
  if (!desktop) {
    tester.platformDispatcher.textScaleFactorTestValue = 1.7;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }
  await tester.pumpWidget(
    MaterialApp(
      theme: plannerTheme(),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showEventPicker(context, book, sharing: sharing),
            child: const Text('Open picker'),
          ),
        ),
      ),
    ),
  );
  await _tap(tester, find.text('Open picker'));
  if (!desktop) {
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    final guideline = defaultTargetPlatform == TargetPlatform.iOS
        ? iOSTapTargetGuideline
        : androidTapTargetGuideline;
    await expectLater(tester, meetsGuideline(guideline));
  }
}

Finder _field(String name) => find.byKey(ValueKey('event-$name'));

// Isolate the access controls from the network. The server has separate
// integration tests for invitations, membership and revocation.
class _SharedEvent extends Fake implements EventEntry {
  @override
  final id = 'reception';
  @override
  final store = PlannerStore()..weddingName = 'Reception';
  @override
  bool owner = true;
  @override
  bool get shared => true;
  @override
  bool get pinned => false;
  @override
  EventSync status = EventSync.live;
  @override
  String? error;
  @override
  String get serverUrl => 'https://host.example';
}

class _SharingBook extends ChangeNotifier implements EventBook {
  @override
  final _SharedEvent active = _SharedEvent();
  final members = [
    const EventMember('a', 'Alex', true),
    const EventMember('b', 'Sam', false),
  ];
  @override
  List<EventMember>? activeNow;
  bool pending = false;
  bool? keptLocal;
  void syncState(EventSync status) {
    active.status = status;
    notifyListeners();
  }

  @override
  Future<void> retry() async => syncState(EventSync.live);

  @override
  Future<void> resolve({required bool keepLocal}) async {
    keptLocal = keepLocal;
    syncState(EventSync.live);
  }

  @override
  Future<EventPeople> people() async => EventPeople(members, pending);
  @override
  Future<EventInvite> invite() async {
    pending = true;
    return EventInvite(
      'EV1.test',
      DateTime.now().add(const Duration(minutes: 15)),
    );
  }

  @override
  Future<void> cancelInvite() async => pending = false;
  @override
  Future<void> revoke(String memberId) async =>
      members.removeWhere((member) => member.id == memberId);
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

void main() {
  testWidgets(
    'an owner can privately copy and cancel an invite and remove an editor',
    (tester) async {
      final book = _SharingBook();
      addTearDown(book.dispose);
      String? copied;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copied = call.arguments['text'];
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await _open(tester, book, sharing: true);
      expect(find.text('Editor · Active now'), findsNothing);
      book.activeNow = [book.members.last];
      book.syncState(EventSync.live);
      await tester.pumpAndSettle();
      expect(find.text('Editor · Active now'), findsOneWidget);
      expect(find.text('Owner · Active now'), findsNothing);
      await _tap(tester, find.text('Create invite'));
      expect(copied, isNull);
      expect(find.text('EV1.test'), findsNothing);
      await _tap(tester, find.text('Copy invite code'));
      expect(copied, 'EV1.test');
      await _tap(tester, find.text('Cancel invite'));
      expect(book.pending, isFalse);
      expect(find.text('Create invite'), findsOneWidget);
      expect(find.byTooltip('Remove Alex'), findsNothing);
      await _tap(tester, find.byTooltip('Remove Sam'));
      await _tap(tester, find.text('Remove access'));
      expect(book.members.single.name, 'Alex');
      expect(find.text('Sam'), findsNothing);
    },
    variant: _platforms,
  );

  testWidgets('an editor sees only their own access and can leave', (
    tester,
  ) async {
    final book = _SharingBook();
    book.active.owner = false;
    addTearDown(book.dispose);
    await _open(tester, book, sharing: true);
    expect(find.text('Create invite'), findsNothing);
    expect(find.text('Devices with access'), findsNothing);
    expect(find.text('Stop sharing'), findsNothing);
    await _tap(tester, find.text('Leave event'));
    await _tap(tester, find.text('Cancel'));
    book.syncState(EventSync.denied);
    await tester.pumpAndSettle();
    expect(find.text('Remove from device'), findsOneWidget);
    expect(find.text('Connection details'), findsNothing);
  });

  testWidgets('retry offline sync and preserve both changes on a conflict', (
    tester,
  ) async {
    final book = _SharingBook();
    book.active.status = EventSync.offline;
    addTearDown(book.dispose);
    await _open(tester, book, sharing: true);
    await _tap(tester, find.text('Retry sync'));
    expect(book.active.status, EventSync.live);
    book.syncState(EventSync.conflict);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Remove Sam'), findsOneWidget);
    await _tap(tester, find.text('Discard local changes'));
    await _tap(tester, find.text('Cancel'));
    expect(book.keptLocal, isNull);
    await _tap(tester, find.text('Keep both versions'));
    expect(book.keptLocal, isTrue);
    expect(find.text('Discard local changes'), findsNothing);
  });

  testWidgets(
    'a failed write leaves the draft open for retry and links a chosen date to the calendar',
    (tester) async {
      var fail = false;
      final book = await EventBook.open(
        raw: null,
        write: (_) async {
          if (fail) throw StateError('Out of space');
        },
      );
      addTearDown(book.dispose);
      final original = book.active;
      await _open(tester, book);
      await _tap(tester, find.text('New event'));
      await tester.enterText(_field('name'), 'Celebration');
      await _tap(tester, find.text('Set event date'));
      await _tap(tester, find.text('OK'));
      fail = true;
      await _tap(tester, find.text('Create event'));
      expect(
        find.textContaining('Could not save the event library'),
        findsOneWidget,
      );
      expect(book.events.single, original);
      expect(book.active, original);
      expect(find.text('Celebration'), findsOneWidget);
      fail = false;
      await _tap(tester, find.text('Create event'));
      expect(book.active.store.events.single.title, 'Celebration');
      expect(book.active.store.budget, 0);
    },
  );

  testWidgets(
    'create a blank event, switch back and preserve the original plan',
    (tester) async {
      final book = await EventBook.open(raw: null, write: (_) async {});
      addTearDown(book.dispose);
      final original = book.active;
      original.store.setWedding('Ceremony', DateTime(2027, 5, 22));
      await original.store.saved;
      final initial = original.store.exportJson();
      await _open(tester, book);
      expect(find.text('My events'), findsOneWidget);
      await _tap(tester, find.text('New event'));
      await tester.enterText(_field('budget'), '-5');
      await _tap(tester, find.text('Create event'));
      expect(find.text('Enter an event name.'), findsOneWidget);
      expect(find.textContaining('Use a number'), findsOneWidget);
      expect(book.events, hasLength(1));
      await tester.enterText(_field('name'), 'Welcome dinner');
      await tester.enterText(_field('budget'), '1,294.25');
      if (defaultTargetPlatform != TargetPlatform.macOS) {
        tester.view.physicalSize = const Size(640, 320);
        tester.view.viewInsets = const FakeViewPadding(bottom: 190);
        await tester.pumpAndSettle();
        expect(find.text('Welcome dinner'), findsOneWidget);
        tester.view.resetViewInsets();
        tester.view.physicalSize = const Size(320, 640);
        await tester.pumpAndSettle();
      }
      await _tap(tester, find.text('Set event date'));
      await _tap(tester, find.text('Cancel'));
      await _tap(tester, find.text('Create event'));
      expect(book.events, hasLength(2));
      expect(book.active.store.weddingName, 'Welcome dinner');
      expect(book.active.store.weddingDate, isNull);
      expect(book.active.store.budget, 1294.25);
      expect(book.active.store.options, isEmpty);
      expect(book.active.store.tasks, isEmpty);
      expect(book.active.store.guests, isEmpty);
      expect(book.active.store.notes, isEmpty);
      expect(book.active.store.events, isEmpty);
      await _tap(tester, find.text('Open picker'));
      await _tap(tester, find.text('Ceremony'));
      expect(book.active.id, original.id);
      expect(book.active.store.exportJson(), initial);
      expect(find.text('My events'), findsNothing);
    },
    variant: _platforms,
  );

  testWidgets('host setup stays separate from an editor’s invitation', (
    tester,
  ) async {
    final book = await EventBook.open(raw: null, write: (_) async {});
    addTearDown(book.dispose);
    final data = jsonEncode({
      'url': 'https://host.example',
      'createKey': 'A' * 43,
    });
    final encoded = base64Url.encode(utf8.encode(data)).replaceAll('=', '');
    final code = 'EA1.$encoded';
    await _open(tester, book);
    await _tap(tester, find.text('Share event'));
    await tester.enterText(_field('host-code'), code);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(_field('host-code')).obscureText, isTrue);
    expect(find.text('Connect to https://host.example'), findsOneWidget);
    await _tap(tester, find.byTooltip('Back to events'));
    await _tap(tester, find.text('Join event'));
    expect(
      tester.widget<TextField>(_field('invite-code')).controller!.text,
      isEmpty,
    );
    await tester.enterText(_field('device'), 'Pat’s phone');
    await tester.enterText(_field('invite-code'), code);
    await _tap(tester, find.text('Join event'));
    expect(find.textContaining('private host setup code'), findsOneWidget);
    expect(book.events, hasLength(1));
    expect(book.hasHost, isFalse);
    expect(book.active.shared, isFalse);
  }, variant: _platforms);

  testWidgets(
    'deleting the selected local event requires confirmation and leaves the others intact',
    (tester) async {
      final book = await EventBook.open(raw: null, write: (_) async {});
      addTearDown(book.dispose);
      final original = book.active;
      await book.create(name: 'After party', budget: 1000);
      await _open(tester, book);
      await _tap(tester, find.byTooltip('Delete event'));
      await _tap(tester, find.text('Cancel'));
      expect(book.events, hasLength(2));
      await _tap(tester, find.byTooltip('Delete event'));
      await _tap(tester, find.text('Delete event'));
      expect(book.events.single.id, original.id);
      expect(book.active.id, original.id);
    },
  );
}
