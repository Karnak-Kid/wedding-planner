import 'package:everafter/features/organizer_pages.dart';
import 'package:everafter/mobile.dart';
import 'package:everafter/planner.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'Notebook creates, searches by body, edits, and confirms deletion',
    (tester) async {
      final store = PlannerStore();
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: NotesPage(store: store)),
        ),
      );
      await tester.tap(find.text('New note'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save note'));
      await tester.pump();
      expect(find.text('Give your note a title.'), findsOneWidget);
      final fields = find.descendant(
        of: find.byType(PlannerEditor),
        matching: find.byType(EditableText),
      );
      await tester.enterText(fields.at(0), 'Table flowers');
      await tester.enterText(fields.at(1), 'Ask about dahlias in September.');
      await tester.tap(find.text('Save note'));
      await tester.pumpAndSettle();
      expect(store.notes.single.body, contains('dahlias'));
      await tester.enterText(find.byType(EditableText), 'zinnias');
      await tester.pump();
      expect(find.text('No matching notes'), findsOneWidget);
      await tester.enterText(find.byType(EditableText), 'DAHLIAS');
      await tester.pump();
      expect(find.text('Table flowers'), findsOneWidget);
      await tester.tap(find.text('Table flowers'));
      await tester.pumpAndSettle();
      await tester.enterText(fields.at(0), 'Florist questions');
      await tester.tap(find.text('Save note'));
      await tester.pumpAndSettle();
      expect(store.notes.single.title, 'Florist questions');
      await tester.tap(find.text('Florist questions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(find.text('Delete this note?'), findsOneWidget);
      await tester.tap(find.text('Cancel').last);
      await tester.pumpAndSettle();
      expect(store.notes, hasLength(1));
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete').last);
      await tester.pumpAndSettle();
      expect(store.notes, isEmpty);
      expect(tester.takeException(), isNull);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.iOS,
      TargetPlatform.android,
      TargetPlatform.macOS,
    }),
  );

  testWidgets(
    'A to-do opened from a calendar date keeps its due date and can be completed and rescheduled',
    (tester) async {
      final store = PlannerStore();
      final apple = defaultTargetPlatform == TargetPlatform.iOS;
      final phone = defaultTargetPlatform != TargetPlatform.macOS;
      tester.view.physicalSize = phone
          ? const Size(360, 740)
          : const Size(1024, 768);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final date = DateTime(2027, 7, 8);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => FilledButton(
                onPressed: () => showTaskEditor(context, store, date: date),
                child: const Text('Create on calendar'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Create on calendar'));
      await tester.pumpAndSettle();
      final fields = find.descendant(
        of: find.byType(PlannerEditor),
        matching: find.byType(EditableText),
      );
      await tester.enterText(fields.first, 'Review menu');
      await tester.enterText(fields.at(1), 'Ask about a vegan main.');
      await tester.tap(find.text('Save to-do'));
      await tester.pumpAndSettle();
      expect(store.tasks.single.due, date);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: TasksPage(store: store)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Checkbox));
      await tester.pumpAndSettle();
      expect(store.tasks.single.done, isTrue);
      expect(find.text('Review menu'), findsNothing);
      await tester.tap(find.text(phone ? 'Done 1' : 'Completed · 1'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Review menu'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Remove due date'));
      await tester.tap(find.text('Save to-do'));
      await tester.pumpAndSettle();
      expect(store.tasks.single.due, isNull);
      expect(store.tasks.single.notes, 'Ask about a vegan main.');
      await tester.tap(find.text('Review menu'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Choose date'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(apple ? 'Done' : 'OK'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save to-do'));
      await tester.pumpAndSettle();
      expect(
        DateUtils.isSameDay(store.tasks.single.due, DateTime.now()),
        isTrue,
      );
      await tester.tap(find.text('Review menu'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete').last);
      await tester.pumpAndSettle();
      expect(store.tasks, isEmpty);
      expect(tester.takeException(), isNull);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.iOS,
      TargetPlatform.android,
      TargetPlatform.macOS,
    }),
  );

  testWidgets(
    'phone notebook dismisses search on scroll and keeps save above a landscape keyboard',
    (tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final store = PlannerStore();
      for (var i = 0; i < 40; i++) {
        store.saveNote(
          PlannerNote(
            id: 'id-$i',
            title: 'Note $i',
            body: 'Venue ideas',
            updated: DateTime(2027, 1, 1, i),
          ),
        );
      }
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: NotesPage(store: store)),
        ),
      );
      expect(find.text('Note 0'), findsNothing);
      await tester.enterText(find.byType(EditableText), 'Venue');
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isTrue);
      await tester.drag(find.text('Note 38'), const Offset(0, -150));
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isFalse);
      await tester.tap(find.text('Note 36'));
      await tester.pumpAndSettle();
      tester.view.physicalSize = const Size(740, 360);
      tester.view.viewInsets = const FakeViewPadding(bottom: 200);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText).last, 'Revised');
      await tester.pumpAndSettle();
      expect(tester.getBottomLeft(find.text('Save note')).dy, lessThan(160));
      await tester.tap(find.text('Save note'));
      await tester.pumpAndSettle();
      expect(store.notes.singleWhere((n) => n.id == 'id-36').body, 'Revised');
      expect(tester.takeException(), isNull);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.iOS,
      TargetPlatform.android,
    }),
  );
}
