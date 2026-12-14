import 'package:cupertino_ui/cupertino_ui.dart' as ios;
import 'package:everafter/main.dart';
import 'package:everafter/planner.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const phones = TargetPlatformVariant({
  TargetPlatform.iOS,
  TargetPlatform.android,
});
bool get apple => defaultTargetPlatform == TargetPlatform.iOS;
Finder get navigation =>
    find.byType(apple ? ios.CupertinoTabBar : NavigationBar);

Future<void> _open(
  WidgetTester tester,
  PlannerStore store, {
  double scale = 1,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(320, 640);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(EverafterApp(store: store));
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder control) async {
  await tester.ensureVisible(control.first);
  await tester.tap(control.first);
  await tester.pumpAndSettle();
}

Future<void> _tab(WidgetTester tester, String label) =>
    _tap(tester, find.descendant(of: navigation, matching: find.text(label)));

void main() {
  testWidgets(
    'switching tools retains position and reselecting the current tab scrolls to the top',
    (tester) async {
      await _open(tester, PlannerStore.sample());
      final heading = find.text('Wedding budget');
      expect(heading.hitTestable(), findsOneWidget);
      await tester.dragFrom(const Offset(105, 360), const Offset(0, -215));
      await tester.pumpAndSettle();
      expect(heading.hitTestable(), findsNothing);
      await _tab(tester, 'Calendar');
      await _tab(tester, 'Budget');
      expect(heading.hitTestable(), findsNothing);
      await _tab(tester, 'Budget');
      expect(heading.hitTestable(), findsOneWidget);
    },
    variant: phones,
  );

  testWidgets(
    'settings keeps a draft through rotation, date cancellation and large text',
    (tester) async {
      final store = PlannerStore.sample();
      final original = store.exportJson();
      await _open(tester, store, scale: 1.7);
      await _tap(tester, find.byTooltip('Planner settings'));
      await tester.enterText(find.byType(EditableText), 'A garden wedding');
      tester.view.viewInsets = const FakeViewPadding(bottom: 282);
      await tester.pumpAndSettle();
      expect(find.text('Save settings').hitTestable(), findsOneWidget);
      tester.view.physicalSize = const Size(640, 320);
      tester.view.viewInsets = const FakeViewPadding(bottom: 190);
      await tester.pumpAndSettle();
      expect(find.text('Save settings').hitTestable(), findsOneWidget);
      expect(find.text('A garden wedding'), findsOneWidget);
      tester.view.resetViewInsets();
      tester.view.physicalSize = const Size(320, 640);
      await tester.pumpAndSettle();
      await _tap(tester, find.text('Set wedding date'));
      expect(
        find.byType(apple ? ios.CupertinoDatePicker : DatePickerDialog),
        findsOneWidget,
      );
      await _tap(tester, find.text('Cancel'));
      expect(store.exportJson(), original);
      await _tap(tester, find.text('Save settings'));
      expect(store.weddingName, 'A garden wedding');
      expect(store.weddingDate, isNull);
    },
    variant: phones,
  );

  testWidgets(
    'unsaved edits can be retried and a failed reset leaves the plan intact',
    (tester) async {
      var failWrite = true;
      final store = PlannerStore.sample(
        writer: (_) async {
          if (failWrite) throw StateError('Storage unavailable');
        },
      );
      await _open(tester, store);
      store.setWedding('Reception', null);
      await tester.pumpAndSettle();
      expect(find.text('Unsaved'), findsOneWidget);
      failWrite = false;
      await _tap(tester, find.text('Retry'));
      expect(find.text('Saved'), findsOneWidget);
      final saved = store.exportJson();
      await _tap(tester, find.byTooltip('Planner settings'));
      await _tap(tester, find.text('Start a blank plan'));
      expect(
        find.byType(apple ? ios.CupertinoAlertDialog : AlertDialog),
        findsOneWidget,
      );
      failWrite = true;
      await _tap(tester, find.text('Start blank plan'));
      expect(store.exportJson(), saved);
      expect(find.textContaining('current plan is unchanged'), findsOneWidget);
      expect(find.text('Save settings').hitTestable(), findsOneWidget);
    },
    variant: phones,
  );

  testWidgets(
    'a tablet keeps the selected tool and settings draft in split screen',
    (tester) async {
      final store = PlannerStore.sample();
      await _open(tester, store);
      tester.view.physicalSize = const Size(1024, 768);
      await tester.pumpAndSettle();
      expect(navigation, findsNothing);
      await _tap(tester, find.text('To-dos'));
      await _tap(tester, find.text('Planner settings'));
      await tester.enterText(find.byType(EditableText), 'Spring reception');
      tester.view.physicalSize = const Size(507, 768);
      await tester.pumpAndSettle();
      expect(find.text('Spring reception'), findsOneWidget);
      await _tap(tester, find.text('Save settings'));
      expect(store.weddingName, 'Spring reception');
      expect(navigation, findsOneWidget);
      expect(find.text('Add to-do').hitTestable(), findsOneWidget);
      tester.view.physicalSize = const Size(1024, 768);
      await tester.pumpAndSettle();
      expect(navigation, findsNothing);
      expect(find.text('Add to-do').hitTestable(), findsOneWidget);
    },
    variant: phones,
  );

  testWidgets('Android Back dismisses the editor before returning to Budget', (
    tester,
  ) async {
    final store = PlannerStore.sample();
    final original = store.exportJson();
    await _open(tester, store);
    await _tab(tester, 'Notes');
    await _tap(tester, find.text('New note'));
    await tester.enterText(find.byType(EditableText).first, 'Unfinished');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('New note').hitTestable(), findsOneWidget);
    expect(store.exportJson(), original);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Wedding budget').hitTestable(), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
