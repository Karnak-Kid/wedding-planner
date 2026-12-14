import 'package:everafter/events/event_book.dart';
import 'package:everafter/features/budget_page.dart';
import 'package:everafter/features/calendar_page.dart';
import 'package:everafter/features/guests_page.dart';
import 'package:everafter/features/organizer_pages.dart';
import 'package:everafter/main.dart' as app;
import 'package:everafter/mobile.dart';
import 'package:everafter/planner.dart';
import 'package:everafter/storage.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('open the saved planner and navigate all five tools', (
    tester,
  ) async {
    await app.main();
    await tester.pumpAndSettle();
    final planner = find.byType(app.EverafterApp);
    expect(planner, findsOneWidget);
    final store = tester.widget<app.EverafterApp>(planner).store;
    expect(store.storageError, isNull);
    expect(find.byType(BudgetPage), findsOneWidget);

    // A clean install writes the sample plan. Never edit an existing plan.
    expect(await loadPlan(), isNotNull);
    for (final (label, page) in [
      ('Calendar', CalendarPage),
      ('To-dos', TasksPage),
      ('Notes', NotesPage),
      ('Guests', GuestsPage),
      ('Budget', BudgetPage),
    ]) {
      await tester.tap(find.text(label).hitTestable().first);
      await tester.pumpAndSettle();
      expect(find.byType(page), findsOneWidget);
    }

    // Recreate the bootstrap so the second load goes through native storage.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(const app.EverafterBootstrap());
    await tester.pumpAndSettle();
    final reopened = tester.widget<app.EverafterApp>(planner).store;
    expect(reopened.storageError, isNull);
    expect(reopened.exportJson() == store.exportJson(), isTrue);
  });

  testWidgets('create an isolated event and open the invitation form', (
    tester,
  ) async {
    String? disk;
    final book = await EventBook.open(
      raw: PlannerStore.sample().exportJson(),
      write: (value) async => disk = value,
    );
    addTearDown(book.dispose);
    await tester.pumpWidget(
      app.EverafterApp(store: book.active.store, book: book),
    );
    await tester.pumpAndSettle();
    Future<void> tap(String text) async {
      final target = find.text(text).last;
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tap('My events');
    await tap('New event');
    await tester.enterText(find.byKey(const ValueKey('event-name')), 'Reunion');
    await tester.enterText(find.byKey(const ValueKey('event-budget')), '300');
    await tester.pumpAndSettle();
    await tap('Create event');
    expect(book.active.store.weddingName, 'Reunion');
    expect(book.active.store.guests, isEmpty);
    final reopened = await EventBook.open(raw: disk, write: (_) async {});
    addTearDown(reopened.dispose);
    expect(reopened.events, hasLength(2));
    expect(reopened.active.store.budget, 300);
    await tap('My events');
    await tap('Join event');
    expect(find.byType(EditableText), findsAtLeastNWidgets(2));
  });

  testWidgets('create and reopen a note using an isolated plan', (
    tester,
  ) async {
    final sample = PlannerStore.sample();
    await tester.pumpWidget(app.EverafterApp(store: sample));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Notes').hitTestable().first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('New note').hitTestable().first);
    await tester.pumpAndSettle();
    final fields = find.descendant(
      of: find.byType(PlannerEditor),
      matching: find.byType(EditableText),
    );
    await tester.enterText(fields.first, 'Ceremony flowers');
    await tester.enterText(fields.last, 'Ask about peonies.');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save note').hitTestable());
    await tester.pumpAndSettle();
    expect(
      sample.notes.any(
        (note) =>
            note.title == 'Ceremony flowers' &&
            note.body == 'Ask about peonies.',
      ),
      isTrue,
    );
    await tester.tap(find.text('Ceremony flowers').hitTestable());
    await tester.pumpAndSettle();
    expect(
      tester.widget<EditableText>(fields.last).controller.text,
      'Ask about peonies.',
    );
  });
}
