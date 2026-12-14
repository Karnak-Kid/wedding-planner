import 'package:everafter/features/budget_page.dart';
import 'package:everafter/mobile.dart';
import 'package:everafter/planner.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'picking a quote updates the row and venue, and editing keeps the other quotes',
    (tester) async {
      final line =
          const CostItem(
            id: 'dinner',
            name: 'Dinner',
            category: 'Catering',
            amount: 1000,
            perGuest: false,
          ).withChoices(const [
            CostChoice(
              id: 'buffet',
              name: 'Market buffet',
              amount: 1000,
              perGuest: false,
            ),
            CostChoice(
              id: 'plated',
              name: 'Plated menu',
              amount: 16.5,
              perGuest: true,
            ),
          ], 'buffet');
      final store = PlannerStore()
        ..saveOption(
          BudgetOption(
            id: 'hall',
            name: 'Town hall',
            description: '',
            guests: 80,
            items: [
              line,
              const CostItem(
                id: 'flowers',
                name: 'Flowers',
                category: 'Flowers',
                amount: 200,
                perGuest: false,
              ),
            ],
          ),
        )
        ..setBudget(1400, 'USD')
        ..selectDisplayCurrency('EGP', rate: 50);
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: BudgetPage(store: store)),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> tap(Finder f) async {
        await tester.ensureVisible(f);
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      expect(store.selectedOption!.total, 1200);
      await tap(find.text('Market buffet'));
      expect(find.textContaining(store.money(1320)), findsWidgets);
      await tap(find.text('Plated menu'));
      expect(store.selectedOption!.total, 1520);
      expect(find.text('Over budget'), findsOneWidget);
      expect(find.text(store.money(1520)), findsWidgets);
      expect(find.text(store.money(1320)), findsWidgets);
      expect(store.selectedOption!.items.length, 2);
      expect(store.selectedOption!.items.last.amount, 200);

      await tap(find.text('Dinner'));
      final fields = find.descendant(
        of: find.byType(PlannerEditor),
        matching: find.byType(EditableText),
      );
      await tester.enterText(fields.first, 'Reception dinner');
      await tester.enterText(fields.last, '900'); // 18 USD per guest.
      await tap(find.text('Save changes'));
      final edited = store.selectedOption!.items.first;
      expect(edited.name, 'Reception dinner');
      expect(edited.choices.length, 2);
      expect(edited.selectedChoiceId, 'plated');
      expect(edited.selectedChoice!.amount, 18);
      expect(edited.choices.first.amount, 1000);
      expect(store.selectedOption!.total, 1640);
      await tap(find.text('Plated menu'));
      await tap(find.text('Market buffet'));
      expect(store.selectedOption!.total, 1200);
      expect(find.text('Budget remaining'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
