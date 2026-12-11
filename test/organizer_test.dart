import 'package:everafter/features/organizer_pages.dart';
import 'package:everafter/planner.dart';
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
        of: find.byType(AlertDialog),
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
  );

  testWidgets(
    'A to-do opened from a calendar date keeps its due date and can be completed and rescheduled',
    (tester) async {
      final store = PlannerStore();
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
        of: find.byType(AlertDialog),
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
      await tester.tap(find.text('Completed · 1'));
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
      await tester.tap(find.text('OK'));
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
  );
}
