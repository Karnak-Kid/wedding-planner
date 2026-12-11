import 'dart:convert';
import 'dart:typed_data';

import 'package:everafter/features/budget_art.dart';
import 'package:everafter/features/budget_page.dart';
import 'package:everafter/planner.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

Uint8List _samplePhoto(int red) {
  final sample = img.Image(width: 12, height: 9)
    ..clear(img.ColorRgb8(red, 50, 80));
  return img.encodeJpg(sample);
}

Future<void> _open(
  WidgetTester tester,
  PlannerStore store,
  Size size,
  Future<Uint8List?> Function() picker,
) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: BudgetPage(store: store, photoPicker: picker),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Finder _photo(String name) => find.byWidgetPredicate(
  (w) =>
      w is Image &&
      w.semanticLabel == 'Photo of $name' &&
      w.fit == BoxFit.cover,
);

void main() {
  for (final width in [360.0, 1200.0]) {
    testWidgets(
      'venue card corners and independent photo actions at width $width',
      (tester) async {
        final store = PlannerStore.sample();
        final first = store.selectedOption!;
        final other = store.options.firstWhere((venue) => venue.id != first.id);
        final photo = _samplePhoto(52);
        var picks = 0;
        await _open(tester, store, Size(width, 900), () async {
          picks++;
          return photo;
        });

        Future<void> checkCard(BudgetOption venue) async {
          final card = find.byKey(ValueKey(venue.id));
          await tester.ensureVisible(card);
          await tester.pumpAndSettle();
          final hasPhoto = venue.photoBase64 != null;
          final action = hasPhoto
              ? 'Change photo for ${venue.name}'
              : 'Add photo to ${venue.name}';
          final control = find.descendant(
            of: card,
            matching: find.bySemanticsLabel(action),
          );
          expect(control, findsOneWidget);
          expect(
            find.descendant(
              of: card,
              matching: find.byWidgetPredicate(
                (widget) => widget is Tooltip && widget.message == action,
              ),
            ),
            findsOneWidget,
          );
          expect(tester.getSemantics(control).flagsCollection.isButton, isTrue);
          expect(
            find.descendant(of: control, matching: find.byType(Text)),
            findsNothing,
          );
          expect(
            find.descendant(of: control, matching: find.byType(Icon)),
            findsOneWidget,
          );
          final circle = find.descendant(
            of: control,
            matching: find.byWidgetPredicate(
              (widget) => switch (widget) {
                Ink(decoration: BoxDecoration(shape: BoxShape.circle)) => true,
                _ => false,
              },
            ),
          );
          expect(circle, findsOneWidget);
          final bounds = tester.getRect(card), button = tester.getRect(control);
          expect(button.width, closeTo(button.height, 1));
          expect(button.shortestSide, greaterThanOrEqualTo(48));
          expect(button.top - bounds.top, inInclusiveRange(0, 15));
          expect(bounds.right - button.right, inInclusiveRange(0, 15));
          expect(
            find.descendant(
              of: card,
              matching: find.textContaining(
                RegExp(r'\bOPTION\s*#?\s*\d+', caseSensitive: false),
              ),
            ),
            findsNothing,
          );
          final badge = find.descendant(
            of: card,
            matching: find.text('Selected'),
          );
          if (store.selectedOptionId == venue.id) {
            expect(badge, findsOneWidget);
            expect(
              find.descendant(
                of: card,
                matching: find.byIcon(Icons.check_rounded),
              ),
              findsOneWidget,
            );
            final rect = tester.getRect(badge);
            expect(rect.left - bounds.left, inInclusiveRange(0, 45));
            expect(rect.top - bounds.top, inInclusiveRange(0, 22));
            expect(rect.right, lessThan(button.left));
          } else {
            expect(badge, findsNothing);
          }
        }

        for (final venue in store.options) {
          await checkCard(venue);
        }
        await _tap(tester, find.bySemanticsLabel('Add photo to ${other.name}'));
        expect(picks, 1);
        expect(store.selectedOptionId, first.id);
        expect(_photo(other.name), findsOneWidget);
        final card = find.byKey(ValueKey(other.id));
        await _tap(
          tester,
          find.descendant(of: card, matching: find.text(other.name)),
        );
        expect(store.selectedOptionId, other.id);
        expect(picks, 1);
        for (final venue in store.options) {
          await checkCard(venue);
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('desktop adds and replaces only the chosen venue thumbnail', (
    tester,
  ) async {
    final store = PlannerStore.sample();
    final venue = store.options[1];
    final selected = store.selectedOptionId;
    final picks = [_samplePhoto(20), _samplePhoto(190)];
    var next = 0;
    await _open(
      tester,
      store,
      const Size(1200, 950),
      () async => picks[next++],
    );
    await tester.ensureVisible(
      find.bySemanticsLabel('Add photo to ${venue.name}'),
    );
    tester.semantics.tap(find.semantics.byLabel('Add photo to ${venue.name}'));
    await tester.pumpAndSettle();
    expect(store.options[1].photoBase64, base64Encode(picks[0]));
    expect(_photo(venue.name), findsOneWidget);
    expect(store.options.first.photoBase64, isNull);
    expect(store.selectedOptionId, selected);
    expect(store.options[1].total, venue.total);

    await _tap(tester, find.byTooltip('Manage ${venue.name}'));
    await _tap(
      tester,
      find.widgetWithText(PopupMenuItem<String>, 'Change photo'),
    );
    expect(store.options[1].photoBase64, base64Encode(picks[1]));
    expect(store.options[1].total, venue.total);

    await _tap(tester, find.byTooltip('Manage ${venue.name}'));
    await _tap(tester, find.text('Edit option'));
    final fields = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(EditableText),
    );
    await tester.enterText(fields.first, 'Renamed venue');
    await _tap(tester, find.text('Save changes'));
    expect(store.selectedOption!.photoBase64, base64Encode(picks[1]));
    expect(_photo('Renamed venue'), findsOneWidget);

    await _tap(tester, find.byTooltip('Manage Renamed venue'));
    await _tap(tester, find.text('Duplicate option'));
    expect(store.selectedOption!.id, isNot(venue.id));
    expect(store.selectedOption!.photoBase64, base64Encode(picks[1]));
    expect(store.selectedOption!.total, venue.total);
    expect(_photo('Renamed venue (copy)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'mobile cancellation preserves the photo and removal restores the illustration',
    (tester) async {
      final store = PlannerStore.sample();
      final venue = store.options.first;
      final photo = base64Encode(_samplePhoto(70));
      expect(await store.setVenuePhoto(venue.id, photo), isTrue);
      await _open(tester, store, const Size(360, 780), () async => null);
      await _tap(
        tester,
        find.bySemanticsLabel('Change photo for ${venue.name}'),
      );
      expect(store.options.first.photoBase64, photo);
      expect(_photo(venue.name), findsOneWidget);

      Future<void> remove() async {
        await _tap(tester, find.byTooltip('Manage ${venue.name}'));
        await _tap(tester, find.text('Remove photo'));
      }

      await remove();
      await _tap(tester, find.text('Cancel'));
      expect(store.options.first.photoBase64, photo);
      await remove();
      await _tap(tester, find.widgetWithText(FilledButton, 'Remove photo'));
      expect(store.options.first.photoBase64, isNull);
      expect(store.options.first.total, venue.total);
      expect(_photo(venue.name), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(ValueKey(venue.id)),
          matching: find.byWidgetPredicate(
            (w) => w is CustomPaint && w.painter is VenueIllustration,
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel('Add photo to ${venue.name}'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a read or write failure leaves the previous thumbnail in place',
    (tester) async {
      var failWrites = false;
      final store = PlannerStore.sample(
        writer: (_) async {
          if (failWrites) throw StateError('No storage space');
        },
      );
      final venue = store.options.first;
      final previous = base64Encode(_samplePhoto(20));
      expect(await store.setVenuePhoto(venue.id, previous), isTrue);
      var failPicker = true;
      await _open(tester, store, const Size(1200, 950), () async {
        if (failPicker) throw const FormatException('Unreadable image');
        return _samplePhoto(120);
      });
      final control = find.bySemanticsLabel('Change photo for ${venue.name}');
      await _tap(tester, control);
      expect(find.textContaining('Try another JPEG or PNG'), findsOneWidget);
      expect(store.options.first.photoBase64, previous);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      failPicker = false;
      failWrites = true;
      await _tap(tester, control);
      expect(
        find.textContaining('Check the available storage'),
        findsOneWidget,
      );
      expect(store.options.first.photoBase64, previous);
      expect(_photo(venue.name), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
