import 'package:everafter/features/budget_page.dart';
import 'package:everafter/mobile.dart';
import 'package:everafter/planner.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _item = CostItem(
  id: 'food',
  name: 'Dinner',
  category: 'Catering',
  amount: 123.45,
  perGuest: false,
  isExample: true,
);

Future<ValueNotifier<CostItem>> _open(
  WidgetTester tester, {
  CostItem item = _item,
  PlannerStore? store,
  Size size = const Size(980, 850),
}) async {
  final line = ValueNotifier(item);
  addTearDown(line.dispose);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              final result = await showCostChoicesDialog(
                context,
                store ?? PlannerStore(),
                line.value,
                10,
              );
              if (result != null) line.value = result;
            },
            child: const Text('Open options'),
          ),
        ),
      ),
    ),
  );
  await _tap(tester, find.text('Open options'));
  return line;
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Finder get _fields => find.descendant(
  of: find.byType(PlannerEditor).last,
  matching: find.byType(EditableText),
);

Future<void> _newQuote(WidgetTester tester) async {
  await _tap(tester, find.text('Add quote'));
  await tester.enterText(_fields.first, 'Family dinner');
  await _tap(tester, find.text('Per guest'));
  await tester.enterText(_fields.last, '7.25');
  await _tap(tester, find.text('Add to list'));
}

void main() {
  testWidgets(
    'comparison keeps original selected until another quote is chosen and saved',
    (tester) async {
      final line = await _open(tester);
      await _tap(tester, find.text('Save options'));
      expect(line.value, same(_item));
      await _tap(tester, find.text('Open options'));
      await _newQuote(tester);
      expect(find.text(r'$72.50 total'), findsOneWidget);
      expect(find.text(r'$7.25 × 10 guests'), findsOneWidget);
      expect(find.textContaining('Example price'), findsOneWidget);
      await _tap(tester, find.text('Save options'));
      expect(line.value.choices.length, 2);
      expect(line.value.selectedChoice!.name, 'Original quote');
      expect(line.value.totalFor(10), 123.45);
      await _tap(tester, find.text('Open options'));
      await _tap(tester, find.text('Family dinner'));
      await _tap(tester, find.text('Cancel'));
      expect(line.value.selectedChoice!.name, 'Original quote');
      await _tap(tester, find.text('Open options'));
      tester.semantics.tap(find.semantics.byLabel(RegExp(r'^Family dinner')));
      await tester.pumpAndSettle();
      await _tap(tester, find.text('Save options'));
      expect(line.value.selectedChoice!.name, 'Family dinner');
      expect(line.value.totalFor(10), 72.5);
      expect(line.value.isExample, isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'phone editor validates price and preserves the original amount when renaming in another currency',
    (tester) async {
      final store = PlannerStore()..selectDisplayCurrency('EUR', rate: 0.01);
      final line = await _open(
        tester,
        size: const Size(320, 600),
        store: store,
      );
      await _tap(tester, find.byTooltip('Manage Original quote'));
      expect(
        tester
            .widget<PopupMenuItem<String>>(
              find.ancestor(
                of: find.text('Remove quote'),
                matching: find.byType(PopupMenuItem<String>),
              ),
            )
            .enabled,
        isFalse,
      );
      await _tap(tester, find.text('Edit quote'));
      expect(tester.widget<EditableText>(_fields.last).controller.text, '1.23');
      await tester.enterText(_fields.first, '');
      await tester.enterText(_fields.last, '-10');
      await _tap(tester, find.text('Apply changes'));
      expect(find.text('Enter a name for this quote.'), findsOneWidget);
      expect(find.textContaining('Enter zero or more'), findsOneWidget);
      await tester.enterText(_fields.first, 'Garden dinner');
      await tester.enterText(_fields.last, '1.23');
      await _tap(tester, find.text('Apply changes'));
      await _tap(tester, find.text('Save options'));
      expect(line.value.selectedChoice!.name, 'Garden dinner');
      expect(line.value.amount, 123.45);
      expect(line.value.isExample, isTrue);
      await _tap(tester, find.text('Open options'));
      await _tap(tester, find.byTooltip('Manage Garden dinner'));
      await _tap(tester, find.text('Edit quote'));
      await tester.enterText(_fields.last, '2.00');
      await _tap(tester, find.text('Apply changes'));
      await _tap(tester, find.text('Save options'));
      expect(line.value.amount, 200);
      expect(line.value.isExample, isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'removing the active quote names its replacement and respects both cancellation levels',
    (tester) async {
      const first = CostChoice(
        id: 'a',
        name: 'Buffet',
        amount: 14,
        perGuest: true,
      );
      const second = CostChoice(
        id: 'b',
        name: 'Plated',
        amount: 350,
        perGuest: false,
      );
      final original = _item.withChoices([first, second], second.id);
      final line = await _open(
        tester,
        item: original,
        size: const Size(360, 660),
      );
      Future<void> removePlated() async {
        await _tap(tester, find.byTooltip('Manage Plated'));
        await _tap(tester, find.text('Remove quote'));
        expect(
          find.textContaining('“Buffet” will be selected'),
          findsOneWidget,
        );
      }

      await removePlated();
      await _tap(tester, find.text('Cancel').last);
      expect(find.text('Plated'), findsOneWidget);
      await removePlated();
      await _tap(tester, find.text('Remove quote').last);
      expect(find.text('Plated'), findsNothing);
      await _tap(tester, find.byTooltip('Cancel'));
      expect(line.value, same(original));
      await _tap(tester, find.text('Open options'));
      await removePlated();
      await _tap(tester, find.text('Remove quote').last);
      await _tap(tester, find.text('Save options'));
      expect(line.value.choices.single.id, first.id);
      expect(line.value.totalFor(10), 140);
      expect(tester.takeException(), isNull);
    },
  );
}
