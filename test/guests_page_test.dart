import 'dart:ui' show SemanticsAction, Tristate;

import 'package:everafter/design.dart';
import 'package:everafter/features/guests_page.dart';
import 'package:everafter/guest_csv.dart';
import 'package:everafter/mobile.dart';
import 'package:everafter/planner.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _amira = WeddingGuest(
  id: 'a',
  name: 'Amira Ali',
  side: GuestSide.bride,
  additionalGuests: 2,
);
const _noor = WeddingGuest(id: 'n', name: 'Noor Nabil', side: GuestSide.groom);

Future<void> _open(
  WidgetTester tester,
  GuestsPage page, {
  Size size = const Size(1100, 800),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: plannerTheme(),
      home: Scaffold(body: page),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void _expectGuestWording() {
  final previousWording = RegExp(r'\bpart(?:y|ies)\b', caseSensitive: false);
  expect(find.textContaining(previousWording), findsNothing);
  expect(find.bySemanticsLabel(previousWording), findsNothing);
}

Finder _likely(int count) => find.bySemanticsLabel(
  'Likely to come, $count ${count == 1 ? 'guest' : 'guests'}',
);

Finder _full(int count) => find.bySemanticsLabel(
  'Full total, $count ${count == 1 ? 'guest' : 'guests'}',
);

void _expectViewSelectors(
  WidgetTester tester, {
  required int fullCount,
  required int likelyCount,
  required bool likelySelected,
}) {
  for (final (card, selected) in [
    (_full(fullCount), !likelySelected),
    (_likely(likelyCount), likelySelected),
  ]) {
    final data = tester.getSemantics(card).getSemanticsData();
    expect(data.hasAction(SemanticsAction.tap), isTrue);
    expect(data.flagsCollection.isButton, isTrue);
    expect(
      data.flagsCollection.isSelected,
      selected ? Tristate.isTrue : Tristate.isFalse,
    );
    expect(data.flagsCollection.isToggled, Tristate.none);
    for (final icon in [Icons.expand_less, Icons.expand_more]) {
      expect(
        find.descendant(of: card, matching: find.byIcon(icon)),
        findsNothing,
      );
    }
  }
  expect(find.text('Show all guests'), findsNothing);
}

Finder _sideHeading(String side, int count) => find.bySemanticsLabel(
  '$side’s list, $count ${count == 1 ? 'guest' : 'guests'}',
);

void _expectInlineCount(WidgetTester tester, String side, int count) {
  final heading = _sideHeading(side, count);
  expect(heading, findsOneWidget);
  final title = find.text('$side’s list');
  final number = find.descendant(of: heading, matching: find.text('$count'));
  expect(number, findsOneWidget);
  final titleRect = tester.getRect(title), numberRect = tester.getRect(number);
  expect(numberRect.left - titleRect.right, inInclusiveRange(0, 20));
  expect(numberRect.center.dy, closeTo(titleRect.center.dy, 3));
}

Finder _star(String name, {bool starred = false}) =>
    find.bySemanticsLabel('${starred ? 'Unstar' : 'Star'} $name');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    // The default test font uses square glyphs, which wrap ordinary titles
    // unrealistically on phones. Measure with the same fonts as the app.
    for (final (family, file) in [
      ('Fraunces', 'Fraunces'),
      ('DM Sans', 'DMSans'),
    ]) {
      await (FontLoader(
        family,
      )..addFont(rootBundle.load('assets/fonts/$file.ttf'))).load();
    }
  });
  for (final width in [390.0, 1100.0]) {
    testWidgets(
      'stars and the likely filter count companions across both sides at width $width',
      (tester) async {
        final store = PlannerStore()..importGuests([_amira, _noor]);
        await _open(tester, GuestsPage(store: store), size: Size(width, 920));
        _expectViewSelectors(
          tester,
          fullCount: 4,
          likelyCount: 0,
          likelySelected: false,
        );
        await _tap(tester, _likely(0));
        _expectViewSelectors(
          tester,
          fullCount: 4,
          likelyCount: 0,
          likelySelected: true,
        );
        expect(find.text(_amira.name), findsNothing);
        expect(find.text(_noor.name), findsNothing);
        expect(find.text('No starred guests on this side yet'), findsWidgets);
        await _tap(tester, _full(4));

        // Tapping a star changes only attendance. The row still edits the name.
        final amiraStar = _star(_amira.name);
        await tester.ensureVisible(amiraStar);
        final starFlags = tester.getSemantics(amiraStar).flagsCollection;
        expect(starFlags.isButton, isTrue);
        expect(starFlags.isToggled, Tristate.isFalse);
        expect(
          tester.getSize(amiraStar).shortestSide,
          greaterThanOrEqualTo(48),
        );
        await _tap(tester, amiraStar);
        expect(find.byType(AlertDialog), findsNothing);
        expect(_star(_amira.name, starred: true), findsOneWidget);
        expect(
          tester
              .getSemantics(_star(_amira.name, starred: true))
              .flagsCollection
              .isToggled,
          Tristate.isTrue,
        );
        expect(_likely(3), findsOneWidget);
        await _tap(tester, _star(_noor.name));
        expect(_likely(4), findsOneWidget);
        await _tap(tester, _star(_amira.name, starred: true));
        expect(_likely(1), findsOneWidget);
        await _tap(tester, _likely(1));
        expect(find.text(_amira.name), findsNothing);
        expect(_sideHeading('Bride', 0), findsOneWidget);
        // With stacked phone columns, the second side can begin below the fold.
        if (width < 650) {
          await tester.scrollUntilVisible(
            find.text(_noor.name),
            180,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
        }
        expect(_sideHeading('Groom', 1), findsOneWidget);
        expect(find.text(_noor.name), findsOneWidget);
        await _tap(tester, _star(_noor.name, starred: true));
        if (width < 650) {
          await tester.scrollUntilVisible(
            find.text('Likely to come').first,
            -180,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
        }
        expect(_likely(0), findsOneWidget);
        expect(find.text(_noor.name), findsNothing);
        await _tap(tester, _full(4));
        expect(find.text(_amira.name), findsOneWidget);
        expect(find.text(_noor.name), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('a star belongs to exactly one same-name guest', (tester) async {
    const other = WeddingGuest(
      id: 'other',
      name: 'Amira Ali',
      side: GuestSide.bride,
    );
    final store = PlannerStore()..importGuests([_amira, other]);
    await _open(tester, GuestsPage(store: store));
    final secondStar = find.descendant(
      of: find.byKey(const ValueKey('other')),
      matching: _star(other.name),
    );
    await _tap(tester, secondStar);
    expect(_likely(1), findsOneWidget);
    expect(find.bySemanticsLabel('Full total, 4 guests'), findsOneWidget);
    expect(store.guests.where((g) => g.starred).map((g) => g.id), ['other']);
    await _tap(tester, _likely(1));
    expect(find.byKey(const ValueKey('a')), findsNothing);
    expect(find.byKey(const ValueKey('other')), findsOneWidget);
  });

  testWidgets(
    'creating from the likely view includes the new guest and their companions',
    (tester) async {
      final store = PlannerStore()..saveGuest(_noor);
      await _open(tester, GuestsPage(store: store));
      await _tap(tester, _likely(0));
      await _tap(tester, find.text('Add guest'));
      expect(
        tester
            .widget<SwitchListTile>(
              find.widgetWithText(SwitchListTile, 'Star this guest'),
            )
            .value,
        isTrue,
      );
      final fields = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(EditableText),
      );
      await tester.enterText(fields.first, 'New starred guest');
      await tester.enterText(fields.last, '3');
      await _tap(tester, find.text('Save guest'));
      expect(_likely(4), findsOneWidget);
      expect(find.text('New starred guest'), findsOneWidget);
      expect(find.text(_noor.name), findsNothing);
      expect(find.bySemanticsLabel('Full total, 5 guests'), findsOneWidget);
      // Editor changes are transactional, including its star control.
      await _tap(tester, find.text('New starred guest'));
      await _tap(tester, find.text('Star this guest'));
      await _tap(tester, find.text('Cancel'));
      expect(_likely(4), findsOneWidget);
      await _tap(tester, find.text('New starred guest'));
      await _tap(tester, find.text('Star this guest'));
      await _tap(tester, find.text('Save guest'));
      expect(_likely(0), findsOneWidget);
      expect(find.text('New starred guest'), findsNothing);
      await _tap(tester, _full(5));
      expect(find.text('New starred guest'), findsOneWidget);
      expect(_star('New starred guest'), findsOneWidget);
    },
  );

  testWidgets(
    'editing and removing a starred guest keeps likely headcounts current',
    (tester) async {
      final store = PlannerStore()..importGuests([_amira, _noor]);
      await _open(tester, GuestsPage(store: store));
      await _tap(tester, _star(_amira.name));
      await _tap(tester, find.text(_amira.name));
      final fields = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(EditableText),
      );
      await tester.enterText(fields.first, 'Amira');
      await tester.enterText(fields.last, '4');
      await _tap(tester, find.byType(DropdownButton<GuestSide>));
      await _tap(tester, find.text('Groom').last);
      await _tap(tester, find.text('Save guest'));
      expect(_star('Amira', starred: true), findsOneWidget);
      expect(_likely(5), findsOneWidget);
      expect(_sideHeading('Bride', 0), findsOneWidget);
      expect(_sideHeading('Groom', 6), findsOneWidget);

      await tester.enterText(find.byType(TextField), _noor.name);
      await tester.pumpAndSettle();
      expect(find.text('Amira'), findsNothing);
      expect(_likely(5), findsOneWidget);
      await _tap(tester, find.byTooltip('Clear search'));
      await _tap(tester, find.text('Amira'));
      await _tap(tester, find.text('Remove'));
      await _tap(tester, find.text('Remove guest'));
      expect(_likely(0), findsOneWidget);
      expect(find.bySemanticsLabel('Full total, 1 guest'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  for (final width in [390.0, 1100.0]) {
    testWidgets(
      'full and likely views put headcounts beside the side titles at width $width',
      (tester) async {
        final phone = width < 650;
        const leyla = WeddingGuest(
          id: 'l',
          name: 'Leyla',
          additionalGuests: 1,
          side: GuestSide.bride,
        );
        final store = PlannerStore()..importGuests([_amira, leyla, _noor]);
        await _open(tester, GuestsPage(store: store), size: Size(width, 950));
        Future<void> showSide(String side) async {
          if (phone) {
            await _tap(tester, find.text(side));
            expect(
              find.text(side == 'Bride' ? 'Groom’s list' : 'Bride’s list'),
              findsNothing,
            );
          }
          await tester.ensureVisible(find.text('$side’s list'));
          await tester.pumpAndSettle();
        }

        _expectGuestWording();
        for (final (label, count) in [
          ('Full total', 6),
          ('Likely to come', 0),
        ]) {
          final card = find
              .ancestor(of: find.text(label), matching: find.byType(Column))
              .first;
          final labels = find.descendant(of: card, matching: find.byType(Text));
          expect(tester.widgetList<Text>(labels).map((t) => t.data), [
            label,
            '$count',
          ]);
          expect(
            find.bySemanticsLabel(
              '$label, $count ${count == 1 ? 'guest' : 'guests'}',
            ),
            findsOneWidget,
          );
        }
        for (final side in ['Bride', 'Groom']) {
          // Mobile also has a side selector, which should be the only
          // standalone side label. Neither platform should have a side total card.
          expect(find.text(side), phone ? findsOneWidget : findsNothing);
          expect(
            find.bySemanticsLabel(RegExp('^$side, [0-9]+ guests?\$')),
            findsNothing,
          );
        }
        await showSide('Bride');
        _expectInlineCount(tester, 'Bride', 5);
        await _tap(tester, _star(_amira.name));
        _expectInlineCount(tester, 'Bride', 5);
        await showSide('Groom');
        _expectInlineCount(tester, 'Groom', 1);
        await _tap(tester, _likely(3));
        if (phone) expect(find.text('Bride’s list'), findsNothing);
        _expectInlineCount(tester, 'Groom', 0);
        await showSide('Bride');
        _expectInlineCount(tester, 'Bride', 3);
        await tester.enterText(find.byType(TextField), 'leyla');
        await tester.pumpAndSettle();
        for (final selectLikely in [true, false, false, true]) {
          // Repeat selection with an active search and the bride side chosen.
          await _tap(tester, selectLikely ? _likely(3) : _full(6));
          _expectViewSelectors(
            tester,
            fullCount: 6,
            likelyCount: 3,
            likelySelected: selectLikely,
          );
          _expectInlineCount(tester, 'Bride', selectLikely ? 3 : 5);
          if (phone) expect(find.text('Groom’s list'), findsNothing);
          expect(
            tester.widget<TextField>(find.byType(TextField)).controller!.text,
            'leyla',
          );
          expect(
            find.text('Leyla'),
            selectLikely ? findsNothing : findsOneWidget,
          );
          expect(find.text(_amira.name), findsNothing);
          expect(
            find.text(selectLikely ? '0 matches' : '1 match'),
            findsWidgets,
          );
        }
        await _tap(tester, _full(6));
        await showSide('Groom');
        _expectInlineCount(tester, 'Groom', 1);
        expect(find.text('0 matches'), findsWidgets);
        expect(find.bySemanticsLabel('Full total, 6 guests'), findsOneWidget);
        await _tap(tester, find.byTooltip('Clear search'));
        expect(find.text('1 match'), findsNothing);
        expect(find.text('0 matches'), findsNothing);
        if (phone) {
          await _tap(tester, find.byTooltip('Guest list options'));
          await _tap(tester, find.text('CSV format'));
        } else {
          await _tap(tester, find.byTooltip('CSV format'));
        }
        expect(find.text('Guest CSV format'), findsOneWidget);
        expect(find.textContaining('likely_to_come'), findsWidgets);
        _expectGuestWording();
      },
    );
  }

  for (final width in [390.0, 1100.0]) {
    testWidgets(
      'guest labels show only the name and any companions at width $width',
      (tester) async {
        const single = WeddingGuest(
          id: 's',
          name: 'Sam',
          side: GuestSide.bride,
          additionalGuests: 1,
        );
        final store = PlannerStore()..importGuests([_amira, single, _noor]);
        await _open(tester, GuestsPage(store: store), size: Size(width, 950));
        for (final guest in [_amira, single, _noor]) {
          final name = find.text(guest.name);
          await tester.ensureVisible(name);
          await tester.pumpAndSettle();
          final row = find.byKey(ValueKey(guest.id));
          final rowText = find.descendant(of: row, matching: find.byType(Text));
          expect(tester.widgetList<Text>(rowText).map((t) => t.data), [
            guest.name,
            if (guest.additionalGuests > 0) '+${guest.additionalGuests}',
          ]);
          final edit = find
              .ancestor(of: name, matching: find.byType(InkWell))
              .first;
          expect(tester.getSize(edit).height, greaterThanOrEqualTo(48));
          if (guest.side == GuestSide.bride) {
            final grip = find.descendant(
              of: row,
              matching: find.byType(ReorderableDragStartListener),
            );
            expect(tester.getSize(grip).height, greaterThanOrEqualTo(48));
          }
          final editLabel = tester.getSemantics(edit).label;
          if (guest.additionalGuests > 0) {
            final badge = find.descendant(
              of: row,
              matching: find.text('+${guest.additionalGuests}'),
            );
            expect(
              tester.getCenter(badge).dy,
              closeTo(tester.getCenter(name).dy, 1),
            );
            expect(
              tester.getTopLeft(badge).dx,
              greaterThanOrEqualTo(tester.getTopRight(name).dx),
            );
            expect(
              editLabel,
              matches(
                RegExp(
                  '${guest.additionalGuests} (?:additional guest|companion)',
                ),
              ),
            );
          } else {
            expect(
              editLabel,
              isNot(
                matches(
                  RegExp(
                    'solo|party of|companion|additional guest',
                    caseSensitive: false,
                  ),
                ),
              ),
            );
          }
        }
        expect(find.bySemanticsLabel('Full total, 6 guests'), findsOneWidget);
      },
    );
  }
  testWidgets(
    'importing into an empty plan keeps file order within each side',
    (tester) async {
      final store = PlannerStore();
      final zara = WeddingGuest(id: 'z', name: 'Zara', side: GuestSide.bride);
      await _open(
        tester,
        GuestsPage(store: store, pickCsv: () async => [zara, _noor, _amira]),
      );
      await _tap(tester, find.text('Import CSV'));
      expect(find.textContaining('file’s row order'), findsOneWidget);
      await _tap(tester, find.text('Import guests'));
      expect(store.orderedGuests(GuestSide.bride).map((g) => g.name), [
        'Zara',
        'Amira Ali',
      ]);
      expect(
        tester.getTopLeft(find.text('Zara')).dy,
        lessThan(tester.getTopLeft(find.text('Amira Ali')).dy),
      );
    },
  );
  testWidgets(
    'additional guests count towards their side and move with an edited guest',
    (tester) async {
      final store = PlannerStore()..saveGuest(_noor);
      await _open(tester, GuestsPage(store: store));
      await _tap(tester, find.text('Add guest'));
      _expectGuestWording();
      await _tap(tester, find.text('Save guest'));
      expect(find.text('Enter a guest name.'), findsOneWidget);
      final fields = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(EditableText),
      );
      await tester.enterText(fields.first, 'Amira Ali');
      await tester.enterText(fields.last, '-2');
      await _tap(tester, find.text('Save guest'));
      expect(find.textContaining('whole number'), findsOneWidget);
      await tester.enterText(fields.last, '12');
      await _tap(tester, find.byTooltip('Add one companion'));
      await _tap(tester, find.byTooltip('Remove one companion'));
      await _tap(tester, find.text('Save guest'));
      expect(store.guestCount(GuestSide.bride), 13);
      expect(find.bySemanticsLabel('Full total, 14 guests'), findsOneWidget);
      expect(find.text('+12'), findsOneWidget);
      await _tap(tester, find.text('Amira Ali'));
      await _tap(tester, find.byType(DropdownButton<GuestSide>));
      await _tap(tester, find.text('Groom').last);
      await tester.enterText(fields.last, '2');
      await _tap(tester, find.text('Save guest'));
      expect(_sideHeading('Bride', 0), findsOneWidget);
      expect(_sideHeading('Groom', 4), findsOneWidget);
      await _tap(tester, find.text('Amira Ali'));
      await _tap(tester, find.text('Remove'));
      expect(find.text('Remove this guest?'), findsOneWidget);
      _expectGuestWording();
      await _tap(tester, find.text('Keep guest'));
      expect(store.guests, hasLength(2));
      await _tap(tester, find.text('Remove'));
      await _tap(tester, find.text('Remove guest'));
      expect(store.guests.single.id, 'n');
      expect(find.bySemanticsLabel('Full total, 1 guest'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'phone displays both lists and exports every guest even during a name search',
    (tester) async {
      final store = PlannerStore()..importGuests([_amira, _noor]);
      List<WeddingGuest>? exported;
      await _open(
        tester,
        GuestsPage(
          store: store,
          exportCsv: (guests) async {
            exported = guests;
            return true;
          },
        ),
        size: const Size(360, 740),
      );
      expect(find.bySemanticsLabel('Full total, 4 guests'), findsOneWidget);
      await tester.enterText(find.byType(EditableText), 'no such guest');
      await tester.pumpAndSettle();
      expect(find.text('No matching guests'), findsOneWidget);
      await tester.enterText(find.byType(EditableText), 'noor');
      await tester.pumpAndSettle();
      expect(find.text('No matching guests'), findsNothing);
      expect(find.text('Noor Nabil').hitTestable(), findsOneWidget);
      await _tap(tester, find.text('Groom'));
      expect(find.text('Amira Ali'), findsNothing);
      expect(find.text('Groom’s list'), findsOneWidget);
      expect(find.text('Noor Nabil'), findsOneWidget);
      await _tap(tester, find.byTooltip('Guest list options'));
      await _tap(tester, find.text('Export CSV'));
      expect(exported?.map((g) => g.id), ['a', 'n']);
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        await tester.enterText(find.byType(EditableText), '');
        await tester.pumpAndSettle();
      } else {
        await _tap(tester, find.byTooltip('Clear search'));
      }
      await _tap(tester, find.text('Bride'));
      expect(find.text('Amira Ali'), findsOneWidget);
      await _tap(tester, find.text('Groom'));
      await _tap(tester, find.byTooltip('Add to groom’s list'));
      final fields = find.descendant(
        of: find.byType(PlannerEditor),
        matching: find.byType(EditableText),
      );
      await tester.enterText(fields.first, 'Alex');
      await _tap(tester, find.byTooltip('Add one companion'));
      await _tap(tester, find.text('Save guest'));
      expect(store.guestCount(GuestSide.groom), 3);
      await _tap(tester, find.text('Alex'));
      await _tap(tester, find.text('Bride'));
      await _tap(tester, find.text('Save guest'));
      expect(find.text('Groom’s list'), findsNothing);
      expect(find.text('Alex'), findsOneWidget);
      expect(store.guestCount(GuestSide.bride), 5);
      expect(tester.takeException(), isNull);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.iOS,
      TargetPlatform.android,
    }),
  );

  testWidgets(
    'large text, large companion counts, and phone rotation preserve side and editor state',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.7;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final store = PlannerStore()
        ..saveGuest(_amira)
        ..saveGuest(
          _noor.copyWith(
            side: GuestSide.bride,
            name: 'Alexandra Montgomery Gabriella Montgomery',
            additionalGuests: WeddingGuest.maxAdditionalGuests,
          ),
        );
      await _open(tester, GuestsPage(store: store), size: const Size(320, 640));
      await _tap(tester, find.text('Bride'));
      await _tap(tester, find.text('Add guest'));
      final fields = find.byType(EditableText);
      await tester.enterText(fields.first, 'Diana');
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      expect(
        tester.widget<EditableText>(fields.last).focusNode.hasFocus,
        isTrue,
      );
      await tester.enterText(fields.last, '2');
      tester.view.physicalSize = const Size(640, 320);
      tester.view.viewInsets = const FakeViewPadding(bottom: 170);
      await tester.pumpAndSettle();
      expect(tester.getBottomLeft(find.text('Save guest')).dy, lessThan(150));
      await tester.tap(find.text('Save guest'));
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(store.orderedGuests(GuestSide.bride).last.name, 'Diana');
      expect(store.orderedGuests(GuestSide.bride).last.additionalGuests, 2);
      expect(find.text('Groom’s list'), findsNothing);
      expect(tester.takeException(), isNull);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.iOS,
      TargetPlatform.android,
    }),
  );

  testWidgets(
    'phone CSV help, failed imports and replacement confirmation keep the current list safe',
    (tester) async {
      final store = PlannerStore()..saveGuest(_amira);
      var first = true;
      await _open(
        tester,
        GuestsPage(
          store: store,
          pickCsv: () async {
            if (first) {
              first = false;
              throw const FormatException('Missing name on row 2.');
            }
            return [_noor];
          },
        ),
        size: const Size(360, 740),
      );
      final menu = find.byTooltip('Guest list options');
      await _tap(tester, menu);
      await _tap(tester, find.text('CSV format'));
      expect(find.text('Guest CSV format'), findsOneWidget);
      await _tap(tester, find.text('Close'));
      await _tap(tester, menu);
      await _tap(tester, find.text('Import CSV'));
      expect(find.textContaining('Missing name'), findsOneWidget);
      await _tap(tester, find.text('Close'));
      await _tap(tester, menu);
      await _tap(tester, find.text('Import CSV'));
      await _tap(tester, find.text('Replace entire guest list'));
      await _tap(tester, find.text('Continue'));
      await _tap(tester, find.text('Go back'));
      expect(store.guests.single.id, _amira.id);
      await _tap(tester, find.text('Continue'));
      await _tap(tester, find.text('Replace guest list'));
      expect(store.guests.single.id, _noor.id);
      expect(tester.takeException(), isNull);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.iOS,
      TargetPlatform.android,
    }),
  );

  testWidgets(
    'CSV preview predicts the merge without changing the list until accepted',
    (tester) async {
      final store = PlannerStore()..importGuests([_amira, _noor]);
      final incoming = decodeGuestCsv(
        'name,side,additional_guests,likely_to_come\n'
        'amira   ALI,bride,0,no\n'
        'Cristina,bride,1,yes',
      );
      await _open(
        tester,
        GuestsPage(store: store, pickCsv: () async => incoming),
      );
      await _tap(tester, find.text('Import CSV'));
      expect(find.text('Guests in this file · 3'), findsOneWidget);
      _expectGuestWording();
      expect(find.text('After import · 4 guests'), findsOneWidget);
      expect(find.text('Bride · 3    Groom · 1'), findsOneWidget);
      await _tap(tester, find.text('Cancel'));
      expect(store.guests, hasLength(2));
      expect(store.guestCount(GuestSide.bride), 3);
      expect(_likely(0), findsOneWidget);
      await _tap(tester, find.text('Import CSV'));
      await _tap(tester, find.text('Import guests'));
      expect(store.guests, hasLength(3));
      expect(store.guestCount(GuestSide.bride), 3);
      expect(store.guestCount(GuestSide.groom), 1);
      expect(store.guests.singleWhere((g) => g.id == 'a').additionalGuests, 0);
      expect(_likely(2), findsOneWidget);
      expect(_star('Cristina', starred: true), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('same-name guests can be matched individually or kept separate', (
    tester,
  ) async {
    const otherAmira = WeddingGuest(
      id: 'b',
      name: 'Amira Ali',
      side: GuestSide.bride,
    );
    final store = PlannerStore()
      ..saveGuest(_amira)
      ..saveGuest(otherAmira);
    const incoming = [
      WeddingGuest(
        id: 'csv-1',
        name: 'Amira Ali',
        side: GuestSide.bride,
        additionalGuests: 4,
      ),
      WeddingGuest(
        id: 'csv-2',
        name: 'Amira Ali',
        side: GuestSide.bride,
        additionalGuests: 1,
      ),
    ];
    await _open(
      tester,
      GuestsPage(store: store, pickCsv: () async => incoming),
      size: const Size(390, 800),
    );
    final before = store.exportJson();
    await _tap(tester, find.byTooltip('Guest list options'));
    await _tap(tester, find.text('Import CSV'));
    final preview = find.byType(PlannerEditor);
    expect(find.text('Choose matching guests'), findsOneWidget);
    _expectGuestWording();
    expect(tester.widget<PlannerEditor>(preview).onSubmit, isNull);
    expect(find.textContaining('After import'), findsNothing);
    await _tap(tester, find.byKey(const ValueKey('match-guest-0')));
    await _tap(tester, find.text('List position 1 · +2').last);
    expect(tester.widget<PlannerEditor>(preview).onSubmit, isNull);
    final second = find.byKey(const ValueKey('match-guest-1'));
    final available = tester.widget<DropdownButton<int>>(second).items!;
    expect(available.map((i) => (i.child as Text).data), [
      'List position 2',
      'Add a new guest',
    ]);
    await _tap(tester, second);
    await _tap(tester, find.text('Add a new guest').last);
    expect(find.text('After import · 8 guests'), findsOneWidget);
    expect(find.text('Guests in this file · 7'), findsOneWidget);
    expect(store.exportJson(), before);
    await _tap(tester, find.text('Import guests'));
    expect(store.guests.length, 3);
    expect(store.guests.singleWhere((g) => g.id == 'a').additionalGuests, 4);
    expect(store.guests.singleWhere((g) => g.id == 'b').additionalGuests, 0);
    expect(store.totalGuestCount, 8);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'replacing even with an empty list requires explicit confirmation',
    (tester) async {
      final store = PlannerStore()..saveGuest(_amira);
      await _open(tester, GuestsPage(store: store, pickCsv: () async => []));
      await _tap(tester, find.text('Import CSV'));
      await _tap(tester, find.text('Replace entire guest list'));
      expect(find.text('After import · 0 guests'), findsOneWidget);
      await _tap(tester, find.text('Continue'));
      await _tap(tester, find.text('Go back'));
      expect(store.guests.single.id, 'a');
      await _tap(tester, find.text('Continue'));
      await _tap(tester, find.text('Replace guest list'));
      expect(store.guests, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('cancelled or invalid CSV leaves the full list untouched', (
    tester,
  ) async {
    final store = PlannerStore()..saveGuest(_amira);
    var first = true;
    await _open(
      tester,
      GuestsPage(
        store: store,
        pickCsv: () async {
          if (first) {
            first = false;
            return null;
          }
          throw const FormatException('Row 3 has an invalid side.');
        },
      ),
    );
    await _tap(tester, find.text('Import CSV'));
    expect(find.byType(AlertDialog), findsNothing);
    await _tap(tester, find.text('Import CSV'));
    expect(find.textContaining('Row 3'), findsOneWidget);
    expect(find.textContaining('unchanged'), findsOneWidget);
    await _tap(tester, find.text('Close'));
    expect(store.guests.single.name, _amira.name);
    expect(tester.takeException(), isNull);
  });
}
