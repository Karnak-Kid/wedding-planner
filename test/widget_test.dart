import 'package:cupertino_ui/cupertino_ui.dart' as ios;
import 'package:everafter/design.dart';
import 'package:everafter/main.dart';
import 'package:everafter/planner.dart';
import 'package:everafter/spelling.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await const WeddingSpelling().fetchSpellCheckSuggestions(
      const Locale('en'),
      'hello',
    );
  });
  testWidgets(
    'desktop navigation and wedding date settings are accessible',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final store = PlannerStore.sample();
      await tester.pumpWidget(EverafterApp(store: store));
      await tester.pumpAndSettle();
      expect(find.text('Wedding budget'), findsOneWidget);
      await tester.tap(find.text('Calendar').first);
      await tester.pumpAndSettle();
      expect(find.text('Wedding budget'), findsNothing);
      await tester.tap(find.text('Planner settings'));
      await tester.pumpAndSettle();
      expect(find.text('Copy backup'), findsOneWidget);
      expect(find.byType(PlannerTextField), findsOneWidget);
      await tester.enterText(
        find.byType(EditableText).first,
        'Our garden wedding',
      );
      await tester.tap(find.text('Save settings'));
      await tester.pumpAndSettle();
      expect(store.weddingName, 'Our garden wedding');
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.macOS,
      TargetPlatform.linux,
      TargetPlatform.windows,
    }),
  );
  testWidgets(
    'phone provides bottom navigation for all five tools',
    (tester) async {
      final apple = defaultTargetPlatform == TargetPlatform.iOS;
      final insets = apple
          ? const FakeViewPadding(top: 59, bottom: 34)
          : const FakeViewPadding(top: 24, bottom: 24);
      tester.view.physicalSize = apple
          ? const Size(393, 852)
          : const Size(360, 740);
      tester.view.devicePixelRatio = 1;
      tester.view.padding = insets;
      tester.view.viewPadding = insets;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(EverafterApp(store: PlannerStore.sample()));
      await tester.pumpAndSettle();
      final nav = find.byType(apple ? ios.CupertinoTabBar : NavigationBar);
      expect(nav, findsOneWidget);
      if (!apple) expect(find.byType(NavigationDestination), findsNWidgets(5));
      expect(
        tester.getTopLeft(find.byTooltip('Planner settings')).dy,
        greaterThanOrEqualTo(insets.top),
      );
      expect(
        tester
            .getBottomLeft(
              find.descendant(of: nav, matching: find.text('Budget')).first,
            )
            .dy,
        lessThanOrEqualTo(tester.view.physicalSize.height - insets.bottom),
      );
      for (final label in ['Calendar', 'To-dos', 'Notes', 'Guests', 'Budget']) {
        await tester.tap(
          find.descendant(of: nav, matching: find.text(label)).first,
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        if (label == 'Guests') expect(find.text('Add guest'), findsWidgets);
      }
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.iOS,
      TargetPlatform.android,
    }),
  );
  for (final (size, edge) in const [
    (Size(393, 852), 59.0),
    (Size(440, 956), 62.0),
  ]) {
    testWidgets(
      'rotating an iPhone at $size keeps the selected tool accessible',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(EverafterApp(store: PlannerStore.sample()));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Notes').first);
        await tester.pumpAndSettle();
        final insets = FakeViewPadding(left: edge, right: edge, bottom: 21);
        tester.view.physicalSize = size.flipped;
        tester.view.padding = insets;
        tester.view.viewPadding = insets;
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byType(ios.CupertinoTabBar), findsOneWidget);
        expect(find.text('New note').hitTestable(), findsOneWidget);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    );
  }
  testWidgets(
    'backup preview counts companions and cancel keeps the current list',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final current = PlannerStore.sample();
      final backup = PlannerStore()
        ..saveGuest(
          const WeddingGuest(
            id: 'backup-party',
            name: 'Maya',
            side: GuestSide.bride,
            additionalGuests: 2,
          ),
        );
      await tester.pumpWidget(EverafterApp(store: current));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Planner settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Restore backup'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(EditableText).last,
        backup.exportJson(),
      );
      await tester.tap(find.text('Review backup'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Its guest list includes 3 people.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(current.guests, isEmpty);
      expect(current.options, hasLength(3));
    },
  );
  testWidgets(
    'offline English dictionary recognizes and corrects wedding typos',
    (tester) async {
      final spans = await tester.runAsync(
        () => const WeddingSpelling().fetchSpellCheckSuggestions(
          const Locale('en'),
          'A weding reception',
        ),
      );
      expect(spans, isNotNull);
      expect(spans!, hasLength(1));
      expect(spans.first.suggestions.first, 'wedding');
    },
  );
  testWidgets('prose fields check spelling without interrupting typing', (
    tester,
  ) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: PlannerTextField(controller: controller),
          ),
        ),
      ),
    );
    final fieldHeight = tester.getSize(find.byType(PlannerTextField)).height;
    await tester.enterText(find.byType(TextField), 'A weding');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('wedding'), findsNothing);
    expect(find.textContaining('Check “'), findsNothing);
    expect(find.text('Ignore'), findsNothing);
    expect(tester.getSize(find.byType(PlannerTextField)).height, fieldHeight);
    expect(controller.text, 'A weding');
  });
}
