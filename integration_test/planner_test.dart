import 'package:everafter/features/budget_page.dart';
import 'package:everafter/features/calendar_page.dart';
import 'package:everafter/features/guests_page.dart';
import 'package:everafter/features/organizer_pages.dart';
import 'package:everafter/main.dart' as app;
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
}
