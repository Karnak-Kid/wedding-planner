import 'package:everafter/design.dart';
import 'package:everafter/features/guests_page.dart';
import 'package:everafter/planner.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

WeddingGuest _guest(GuestSide side, String name) =>
    WeddingGuest(id: '${side.name}-$name', name: name, side: side);

Future<void> _show(WidgetTester tester, List<WeddingGuest> guests) async {
  tester.view.physicalSize = const Size(1000, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final store = PlannerStore()..importGuests(guests);
  await tester.pumpWidget(
    MaterialApp(
      theme: plannerTheme(),
      home: Scaffold(body: GuestsPage(store: store)),
    ),
  );
  await tester.pumpAndSettle();
}

Rect _card(WidgetTester tester, String name) => tester.getRect(
  find.ancestor(of: find.text(name), matching: find.byType(InkWell)).first,
);

void main() {
  for (final side in GuestSide.values) {
    for (final otherSideEmpty in [true, false]) {
      final other = side == GuestSide.bride ? GuestSide.groom : GuestSide.bride;
      testWidgets(
        '${side.name} card spacing is consistent beside an ${otherSideEmpty ? 'empty list' : 'oversized name'}',
        (tester) async {
          const longName = 'Alexandra Montgomery Gabriella Montgomery';
          await _show(tester, [
            for (final name in ['Alex', 'Blair', 'Casey']) _guest(side, name),
            if (!otherSideEmpty) _guest(other, longName),
          ]);
          if (otherSideEmpty) {
            expect(find.text('No guests on this side yet'), findsOneWidget);
          } else {
            expect(
              _card(tester, longName).height,
              greaterThan(_card(tester, 'Alex').height),
            );
          }
          final firstGap =
              _card(tester, 'Blair').top - _card(tester, 'Alex').bottom;
          final nextGap =
              _card(tester, 'Casey').top - _card(tester, 'Blair').bottom;
          expect(nextGap, inInclusiveRange(0, 16));
          expect(
            firstGap,
            closeTo(nextGap, 0.1),
            reason: 'The first gap was $firstGap and the next was $nextGap.',
          );
        },
      );
    }
  }

  testWidgets('a long guest column scrolls all the way to its final guest', (
    tester,
  ) async {
    await _show(tester, [
      _guest(GuestSide.bride, 'Sage'),
      for (var i = 0; i < 150; i++)
        _guest(GuestSide.groom, 'Guest ${i.toString().padLeft(3, '0')}'),
    ]);
    final last = find.text('Guest 149');
    await tester.scrollUntilVisible(
      last,
      600,
      maxScrolls: 50,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(last.hitTestable(), findsOneWidget);
    await tester.tap(last);
    await tester.pumpAndSettle();
    expect(find.text('Edit guest'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
