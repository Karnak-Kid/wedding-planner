import 'package:everafter/design.dart';
import 'package:everafter/events/event_bar.dart';
import 'package:everafter/events/event_book.dart';
import 'package:everafter/planner.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _owner = EventMember('a', 'Alex Mac', true);
const _editor = EventMember('b', 'Sam Phone', false);
const _two = 'Active now · 2 devices';
const _one = 'Active now · 1 device';
const _unavailable = 'Active now · Unavailable';
const _platforms = TargetPlatformVariant({
  TargetPlatform.macOS,
  TargetPlatform.iOS,
  TargetPlatform.android,
});

class _Event extends Fake implements EventEntry {
  _Event(this.id, {this.shared = true});
  @override
  final String id;
  @override
  final bool shared;
  @override
  final store = PlannerStore()..weddingName = 'A garden party in the spring';
  @override
  EventSync get status => shared ? EventSync.live : EventSync.local;
  @override
  String? get error => null;
}

class _Book extends Fake with ChangeNotifier implements EventBook {
  @override
  _Event active = _Event('spring');
  @override
  String currentMemberId = _owner.id;
  @override
  List<EventMember>? activeNow;

  void update(List<EventMember>? members) {
    activeNow = members;
    notifyListeners();
  }
}

Future<_Book> _open(WidgetTester tester, {bool large = false}) async {
  final book = _Book();
  addTearDown(book.dispose);
  final desktop = defaultTargetPlatform == TargetPlatform.macOS;
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = desktop
      ? const Size(1200, 800)
      : const Size(320, 600);
  addTearDown(tester.view.reset);
  if (large) {
    tester.platformDispatcher.textScaleFactorTestValue = 1.8;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }
  await tester.pumpWidget(
    MaterialApp(
      theme: plannerTheme(),
      home: Scaffold(
        body: SafeArea(
          child: ListenableBuilder(
            listenable: book,
            builder: (_, _) => Column(
              children: [EventBar(book: book, wide: desktop, settings: () {})],
            ),
          ),
        ),
      ),
    ),
  );
  return book;
}

Future<void> _tap(WidgetTester tester, String label) async {
  await tester.tap(
    label == 'Close' ? find.byTooltip(label) : find.bySemanticsLabel(label),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'active devices update in the open panel for owners and editors',
    (tester) async {
      final book = await _open(tester);
      book.update([_owner, _editor]);
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel(_two), findsOneWidget);
      expect(find.text('AM'), findsOneWidget);
      expect(find.text('SP'), findsOneWidget);
      await _tap(tester, _two);
      final panel = tester.element(find.text('Active now'));
      expect(ModalRoute.of(panel)?.settings.name, 'event-presence');
      expect(find.text('Alex Mac'), findsOneWidget);
      expect(find.text('Sam Phone'), findsOneWidget);
      expect(find.text('Owner'), findsOneWidget);
      expect(find.text('Editor'), findsOneWidget);
      expect(find.text('You'), findsOneWidget);
      expect(
        tester.getCenter(find.text('You')).dy,
        closeTo(tester.getCenter(find.text('Owner')).dy, 1),
      );

      book.update([_owner]);
      await tester.pumpAndSettle();
      expect(find.text('Sam Phone'), findsNothing);
      expect(find.text('Just you'), findsOneWidget);
      await _tap(tester, 'Close');
      expect(find.bySemanticsLabel(_one), findsOneWidget);

      book.currentMemberId = _editor.id;
      book.update([_owner, _editor]);
      await tester.pumpAndSettle();
      await _tap(tester, _two);
      expect(
        tester.getCenter(find.text('You')).dy,
        closeTo(tester.getCenter(find.text('Editor')).dy, 1),
      );
      book.update(null);
      await tester.pumpAndSettle();
      expect(find.text('Alex Mac'), findsNothing);
      expect(find.text('Sam Phone'), findsNothing);
      expect(find.text('You'), findsNothing);
      expect(find.textContaining('unavailable'), findsOneWidget);
      await _tap(tester, 'Close');
      expect(find.bySemanticsLabel(_unavailable), findsOneWidget);
      expect(find.text('AM'), findsNothing);
      expect(find.text('SP'), findsNothing);
    },
    variant: _platforms,
  );

  testWidgets(
    'large type, many devices and long names fit without hiding actions',
    (tester) async {
      final book = await _open(tester, large: true);
      book.update([
        _owner,
        _editor,
        for (var i = 3; i <= 12; i++)
          EventMember('phone$i', 'Shared planning phone number $i', false),
      ]);
      await tester.pumpAndSettle();
      const label = 'Active now · 12 devices';
      final desktop = defaultTargetPlatform == TargetPlatform.macOS;
      expect(find.text(desktop ? '+10' : '+11'), findsOneWidget);
      expect(find.byTooltip('My events').hitTestable(), findsOneWidget);
      expect(find.byTooltip('Manage access').hitTestable(), findsOneWidget);
      if (!desktop) {
        expect(
          find.byTooltip('Planner settings').hitTestable(),
          findsOneWidget,
        );
        final guideline = defaultTargetPlatform == TargetPlatform.iOS
            ? iOSTapTargetGuideline
            : androidTapTargetGuideline;
        await expectLater(tester, meetsGuideline(guideline));
      }
      await _tap(tester, label);
      final last = find.text('Shared planning phone number 12');
      await tester.ensureVisible(last);
      await tester.pumpAndSettle();
      expect(last.hitTestable(), findsOneWidget);
      expect(find.byTooltip('Close').hitTestable(), findsOneWidget);
      await _tap(tester, 'Close');
      expect(tester.takeException(), isNull);
    },
    variant: _platforms,
  );

  testWidgets('private and switched events do not expose other rosters', (
    tester,
  ) async {
    final book = await _open(tester);
    book.active = _Event('private', shared: false);
    book.update(null);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel(RegExp('Active now')), findsNothing);
    book.active = _Event('spring');
    book.update(null);
    await tester.pumpAndSettle();
    await _tap(tester, _unavailable);
    book.update([_owner, _editor]);
    await tester.pumpAndSettle();
    expect(find.text('Sam Phone'), findsOneWidget);

    book.active = _Event('autumn');
    book.update([const EventMember('c', 'Taylor Laptop', true)]);
    await tester.pumpAndSettle();
    expect(find.text('Alex Mac'), findsNothing);
    expect(find.text('Sam Phone'), findsNothing);
    expect(find.text('Taylor Laptop'), findsNothing);
    await _tap(tester, 'Close');
    await _tap(tester, _one);
    expect(find.text('Taylor Laptop'), findsOneWidget);
    expect(find.text('Just you'), findsNothing);
  });
}
