@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:everafter/events/event_book.dart';
import 'package:everafter/planner.dart';
import 'package:flutter_test/flutter_test.dart';

String? _prerequisite() {
  if (Platform.isWindows) {
    return 'The local fixture uses POSIX file permissions.';
  }
  const tools = 'The loopback sharing tests need Node.js 24+ and OpenSSL.';
  try {
    final node = Process.runSync('node', ['--version']);
    final major = int.tryParse(
      node.stdout.toString().split('.').first.replaceFirst('v', ''),
    );
    if (node.exitCode != 0 ||
        major == null ||
        major < 24 ||
        Process.runSync('openssl', ['version']).exitCode != 0) {
      return tools;
    }
  } on ProcessException {
    return tools;
  }
  return null;
}

typedef _Host = ({String code, Directory data, Future<void> Function() stop});

// Use the real protocol, generated TLS certificate and SQLite database. Never
// inherit an existing host's advertised address or read its credentials.
Future<_Host> _startHost({Directory? previous}) async {
  final dir =
      previous ??
      await Directory.systemTemp.createTemp('everafter-event-sync-');
  if (previous == null) addTearDown(() => dir.delete(recursive: true));
  final host = await Process.start(
    'node',
    ['server/server.mjs'],
    environment: {
      'EVERAFTER_BIND': '127.0.0.1',
      'EVERAFTER_PORT': '0',
      'EVERAFTER_DATA': dir.path,
      'EVERAFTER_URL': '',
      'EVERAFTER_ORIGIN': '',
    },
  );
  var stopped = false;
  Future<void> stop() async {
    if (stopped) return;
    stopped = true;
    host.kill();
    await host.exitCode.timeout(
      const Duration(seconds: 5),
      onTimeout: () {
        host.kill(ProcessSignal.sigkill);
        return host.exitCode;
      },
    );
  }

  addTearDown(stop);
  unawaited(host.stderr.drain<void>());
  await host.stdout
      .transform(utf8.decoder)
      .transform(const LineSplitter())
      .firstWhere((line) => line.contains('listening on port'))
      .timeout(const Duration(seconds: 12));
  final code = (await File('${dir.path}/host-code.txt').readAsString()).trim();
  return (code: code, data: dir, stop: stop);
}

/// One installation, including the library bytes that survive an app relaunch.
class _Device {
  late EventBook book;
  String disk = PlannerStore().exportJson();
  int writes = 0;
  bool rejectWrites = false;
  PlannerStore get plan => book.active.store;
  EventSync get status => book.active.status;

  Future<void> open() async {
    book = await EventBook.open(
      raw: disk,
      write: (value) async {
        if (rejectWrites) throw const FileSystemException('Storage full');
        writes++;
        disk = value;
      },
    );
  }

  Future<void> restart() async {
    await plan.saved;
    book.dispose();
    await open();
  }

  // Observe actual controller notifications instead of assuming a round trip
  // takes a particular amount of time on the host running the suite.
  Future<void> until(bool Function() ready, String reason) async {
    if (ready()) return;
    final done = Completer<void>();
    void check() {
      if (!done.isCompleted && ready()) done.complete();
    }

    book.addListener(check);
    try {
      await done.future.timeout(
        const Duration(seconds: 8),
        onTimeout: () {
          fail('Timed out waiting for $reason. Event status was $status.');
        },
      );
    } finally {
      book.removeListener(check);
    }
  }

  Future<void> uploaded() async {
    await plan.saved;
    await until(
      () => status == EventSync.live,
      'the host to acknowledge the save',
    );
  }

  /// Match membership IDs, never display names or local event IDs.
  Future<void> sees(List<_Device> devices) async {
    final ids = {for (final device in devices) device.book.currentMemberId!};
    await until(() {
      final now = book.activeNow;
      return now != null &&
          now.length == ids.length &&
          now.map((member) => member.id).toSet().containsAll(ids);
    }, 'the ${ids.length} active event members');
  }
}

Future<_Device> _install() async {
  final device = _Device();
  await device.open();
  addTearDown(() => device.book.dispose());
  return device;
}

PlannerNote _note(String text) => PlannerNote(
  id: 'menu',
  title: 'Menu',
  body: text,
  updated: DateTime(2028, 3, 4),
);

void main() {
  group('Live event sharing over loopback HTTPS', () {
    late _Host host;
    late _Device owner, partner;

    setUp(() async {
      host = await _startHost();
      owner = await _install();
      partner = await _install();
      owner.plan.setWedding('Private lunch', null);
      await owner.book.create(
        name: 'Reception',
        date: DateTime(2028, 8, 3),
        budget: 5000,
      );
      await owner.book.share(hostCode: host.code, device: 'Alex on Mac');
    });

    Future<void> join() async {
      final invite = await owner.book.invite();
      await partner.book.join(code: invite.code, device: 'Sam on iPhone');
    }

    test('navigation stays on each device while budget order syncs', () async {
      int revision(_Device device) {
        final data = jsonDecode(device.disk) as Json;
        final row = (data['events'] as List).cast<Json>().singleWhere(
          (e) => e['id'] == data['active'],
        );
        final access = row['access'] as Json;
        expect(access.containsKey('base'), isFalse);
        return access['revision'] as int;
      }

      for (final option in PlannerStore.sample().options) {
        owner.plan.saveOption(option);
      }
      owner.plan
        ..selectOption('willow')
        ..selectDisplayCurrency('EUR')
        ..toggleFavoriteCurrency('GBP');
      await owner.uploaded();
      await join();
      expect(partner.plan.selectedOptionId, 'glass');
      expect(partner.plan.favoriteCurrencies, isEmpty);
      expect(partner.plan.displayCurrencyCode, 'USD');
      final initial = revision(owner);
      partner.plan
        ..selectOption('seaside')
        ..selectDisplayCurrency('CAD')
        ..toggleFavoriteCurrency('CAD');
      owner.plan.selectOption('glass');
      await partner.uploaded();
      await owner.uploaded();
      expect(revision(owner), initial);
      expect(revision(partner), initial);
      await partner.restart();
      await partner.uploaded();
      expect(revision(partner), initial);
      expect(partner.plan.selectedOptionId, 'seaside');
      expect(partner.plan.displayCurrencyCode, 'CAD');

      owner.plan.reorderOption('willow', relativeToId: 'glass', after: false);
      await owner.uploaded();
      await partner.until(
        () => partner.plan.options.first.id == 'willow',
        'the new option order',
      );
      expect(partner.plan.selectedOptionId, 'seaside');
      expect(partner.plan.favoriteCurrencies, ['CAD']);
      expect(revision(partner), initial + 1);

      partner.plan.reorderItem(
        'seaside',
        'seaside-0',
        relativeToId: 'seaside-4',
        after: true,
      );
      await partner.uploaded();
      await owner.until(
        () => owner.plan.options.last.items.last.id == 'seaside-0',
        'the new item order',
      );
      expect(owner.plan.selectedOptionId, 'glass');
      expect(owner.plan.displayCurrencyCode, 'EUR');
      expect(owner.plan.favoriteCurrencies, ['GBP']);
      expect(revision(owner), initial + 2);

      owner.plan.deleteOption('seaside');
      await owner.uploaded();
      await partner.until(
        () => partner.plan.options.length == 2,
        'removal of the open option',
      );
      expect(partner.plan.selectedOptionId, 'willow');
      expect(owner.plan.selectedOptionId, 'glass');
    });

    test('local rates survive restart, shared edits and another device resetting its rate', () async {
      owner.plan.selectDisplayCurrency('EUR', rate: .8);
      await owner.plan.saved;
      expect(owner.status, EventSync.live);
      await join();
      expect(partner.plan.displayCurrencyCode, 'USD');
      expect(partner.plan.hasCustomRate('EUR'), isFalse);
      partner.plan.selectDisplayCurrency('EUR', rate: .9);
      await partner.plan.saved;
      expect(partner.status, EventSync.live);
      await partner.restart();
      await partner.uploaded();
      expect(partner.plan.displayRate, .9);
      expect(owner.plan.displayRate, .8);

      // A monetary edit syncs once in the original units. Each editor
      // should see that same price at their own rate.
      partner.plan.setBudget(
        partner.plan.toBase(900),
        partner.plan.currencyCode,
      );
      await partner.uploaded();
      await owner.until(() => owner.plan.budget == 1000, 'the shared budget');
      expect(owner.plan.toDisplay(owner.plan.budget), 800);
      expect(partner.plan.toDisplay(partner.plan.budget), 900);
      owner.plan.resetRate('EUR');
      await owner.plan.saved;
      expect(owner.status, EventSync.live);
      owner.plan.saveNote(_note('Confirmed'));
      await owner.uploaded();
      await partner.until(() => partner.plan.notes.isNotEmpty, 'the note');
      expect(partner.plan.displayRate, .9);
      expect(owner.plan.hasCustomRate('EUR'), isFalse);
    });

    test('EGP prices keep their precision after a USD editor saves', () async {
      await join();
      owner.plan.selectDisplayCurrency('EGP');
      final deposit = owner.plan.toBase(10000);
      final option = PlannerStore.sample().options.first;
      owner.plan.saveOption(
        option.copyWith(
          items: [
            option.items.first.copyWith(amount: deposit),
            option.items[1].copyWith(amount: owner.plan.toBase(100.01)),
          ],
        ),
      );
      await owner.uploaded();
      await partner.until(() => partner.plan.options.isNotEmpty, 'EGP prices');
      expect(partner.plan.displayCurrencyCode, 'USD');
      final received = partner.plan.selectedOption!;
      expect(received.items.first.amount, deposit);
      partner.plan.saveOption(received.copyWith(description: 'Updated in USD'));
      await partner.uploaded();
      await owner.until(
        () => owner.plan.selectedOption?.description == 'Updated in USD',
        'the edited description',
      );
      await owner.restart();
      await owner.uploaded();
      final saved = owner.plan.selectedOption!;
      expect(owner.plan.toDisplay(saved.items.first.amount), 10000);
      expect(owner.plan.toDisplay(saved.total), 20001);
    });

    test('presence updates while editing without saving the plan', () async {
      await owner.sees([owner]);
      final initialPlan = owner.plan.exportJson();
      final ownerWrites = owner.writes;
      owner.book.editing(true);
      await join();
      final partnerWrites = partner.writes;
      await owner.sees([owner, partner]);
      await partner.sees([owner, partner]);
      for (final device in [owner, partner]) {
        final active = device.book.activeNow!;
        expect(active.singleWhere((m) => m.owner).name, 'Alex on Mac');
        expect(active.singleWhere((m) => !m.owner).name, 'Sam on iPhone');
      }

      partner.book.visible(false);
      expect(partner.book.activeNow, isNull);
      await owner.sees([owner]);
      partner.book.visible(true);
      await owner.sees([owner, partner]);
      await partner.sees([owner, partner]);
      partner.book.pause(true);
      expect(partner.book.activeNow, isNull);
      await owner.sees([owner]);
      partner.book.pause(false);
      await owner.sees([owner, partner]);
      await partner.sees([owner, partner]);
      owner.book.editing(false);
      expect(owner.writes, ownerWrites);
      expect(partner.writes, partnerWrites);
      expect(owner.plan.exportJson(), initialPlan);
      expect(partner.plan.exportJson(), initialPlan);
    });

    test('presence follows the open event and never crosses events', () async {
      await join();
      await partner.sees([owner, partner]);
      final reception = owner.book.active;
      final receptionMember = owner.book.currentMemberId;
      await owner.book.select(owner.book.events.first.id);
      expect(owner.book.currentMemberId, isNull);
      expect(owner.book.activeNow, isNull);
      await partner.sees([partner]);

      final third = await _install();
      await owner.book.create(name: 'Birthday', budget: 350);
      await owner.book.share(device: 'Alex on Mac');
      expect(owner.book.currentMemberId, isNot(receptionMember));
      await third.book.join(
        code: (await owner.book.invite()).code,
        device: 'Casey',
      );
      await owner.sees([owner, third]);
      await third.sees([owner, third]);
      await partner.sees([partner]);

      await owner.book.select(reception.id);
      expect(owner.book.currentMemberId, receptionMember);
      await owner.sees([owner, partner]);
      await partner.sees([owner, partner]);
      await third.sees([third]);
      await partner.book.leave();
      await owner.sees([owner]);
      expect(partner.book.activeNow, isNull);
    });

    test(
      'two sessions for one device retain a single active membership',
      () async {
        await join();
        await owner.sees([owner, partner]);
        final member = partner.book.currentMemberId;
        final second = _Device()..disk = partner.disk;
        await second.open();
        try {
          expect(second.book.currentMemberId, member);
          await second.sees([owner, partner]);
          await owner.sees([owner, partner]);
          // Close only one session, then force the owner to get a fresh list.
          partner.book.visible(false);
          owner.book.visible(false);
          await second.sees([second]);
          owner.book.visible(true);
          await owner.sees([owner, second]);
          await second.sees([owner, second]);
        } finally {
          second.book.dispose();
        }
        await owner.sees([owner]);
        await partner.restart();
        expect(partner.book.currentMemberId, member);
        await owner.sees([owner, partner]);
        await partner.sees([owner, partner]);
        expect((await owner.book.people()).members, hasLength(2));
      },
    );

    test(
      'revocation removes active sessions even for identically named devices',
      () async {
        await join();
        final third = await _install();
        await third.book.join(
          code: (await owner.book.invite()).code,
          device: 'Sam on iPhone',
        );
        await owner.sees([owner, partner, third]);
        await partner.sees([owner, partner, third]);
        await third.sees([owner, partner, third]);
        expect(owner.book.activeNow!, hasLength(3));
        await owner.book.revoke(partner.book.currentMemberId!);
        await partner.until(
          () => partner.status == EventSync.denied,
          'revocation',
        );
        expect(partner.book.activeNow, isNull);
        await owner.sees([owner, third]);
        await third.sees([owner, third]);
        await owner.book.stopSharing();
        expect(owner.book.activeNow, isNull);
        await third.until(
          () => third.status == EventSync.denied,
          'sharing to end',
        );
        expect(third.book.activeNow, isNull);
      },
    );

    test('two devices edit all five tools without a manual refresh', () async {
      await join();
      expect(partner.plan.exportJson(), owner.plan.exportJson());
      final day = owner.plan.events.single;
      owner.plan
        ..saveOption(
          const BudgetOption(
            id: 'v',
            name: 'City hall',
            description: '',
            guests: 10,
            items: [
              CostItem(
                id: 'meal',
                name: 'Meal',
                category: 'Catering',
                amount: 85,
                perGuest: true,
              ),
            ],
          ),
        )
        ..saveTask(
          const PlannerTask(
            id: 't',
            title: 'Taste menu',
            done: false,
            notes: '',
            due: null,
          ),
        )
        ..saveEvent(day.copyWith(description: 'Meet outside'));
      await owner.uploaded();
      await partner.until(() => partner.plan.tasks.isNotEmpty, 'the new task');
      expect(partner.plan.selectedOption!.total, 850);
      expect(partner.plan.events.single.description, 'Meet outside');

      partner.plan
        ..setBudget(4600, 'USD')
        ..saveGuest(
          const WeddingGuest(
            id: 'g',
            name: 'Léa',
            side: GuestSide.bride,
            additionalGuests: 1,
          ),
        )
        ..saveNote(_note('Vegetarian entrée'))
        ..saveTask(partner.plan.tasks.single.copyWith(done: true));
      await partner.uploaded();
      await owner.until(
        () => owner.plan.notes.isNotEmpty,
        'the partner’s note',
      );
      expect(owner.plan.totalGuestCount, 2);
      expect(owner.plan.tasks.single.done, isTrue);
      expect(owner.plan.budget, 4600);
      expect(owner.plan.exportJson(), partner.plan.exportJson());
      expect(owner.plan.exportJson(), isNot(contains('createKey')));
      expect(partner.plan.exportJson(), isNot(contains('token')));
    });

    test(
      'only the invited event syncs, including while it is inactive',
      () async {
        await join();
        final reception = owner.book.active;
        final third = await _install();
        await owner.book.create(name: 'Birthday', budget: 350);
        await owner.book.share(device: 'Alex on Mac');
        await third.book.join(
          code: (await owner.book.invite()).code,
          device: 'Casey',
        );
        partner.plan.saveNote(_note('Reception only'));
        third.plan.saveNote(_note('Birthday only'));
        await Future.wait([partner.uploaded(), third.uploaded()]);
        await owner.until(
          () => reception.store.notes.isNotEmpty && owner.plan.notes.isNotEmpty,
          'independent updates from both events',
        );
        expect(owner.plan.notes.single.body, 'Birthday only');
        await owner.book.select(reception.id);
        expect(owner.plan.notes.single.body, 'Reception only');
        expect(owner.book.events.first.store.weddingName, 'Private lunch');
        for (final device in [partner, third]) {
          expect(device.book.hasHost, isFalse);
          expect(device.book.events.where((e) => e.shared), hasLength(1));
          expect(device.disk.contains('Private lunch'), isFalse);
        }
        expect(partner.disk.contains('Birthday'), isFalse);
        expect(third.disk.contains('Reception'), isFalse);
        expect((await owner.book.people()).members.map((m) => m.name), [
          'Alex on Mac',
          'Sam on iPhone',
        ]);
      },
    );

    test(
      'an invite is cancellable, single use and grants editing only',
      () async {
        final third = await _install();
        final rejected = throwsA(isA<EventFailure>());
        final unavailable = throwsA(
          isA<EventFailure>().having((e) => e.status, 'status', 410),
        );
        final cancelled = await owner.book.invite();
        expect((await owner.book.people()).pending, isTrue);
        await owner.book.cancelInvite();
        await expectLater(
          third.book.join(code: cancelled.code, device: 'Casey'),
          unavailable,
        );
        final invite = await owner.book.invite();
        expect(invite.expiresAt.isAfter(DateTime.now()), isTrue);
        await partner.book.join(code: invite.code, device: 'Sam');
        await expectLater(
          third.book.join(code: invite.code, device: 'Casey'),
          unavailable,
        );
        expect(third.book.events.single.shared, isFalse);
        expect(third.disk.contains('Reception'), isFalse);
        final people = await owner.book.people();
        expect(people.pending, isFalse);
        expect(people.members.map((m) => m.owner), [true, false]);
        expect(partner.book.active.owner, isFalse);
        await expectLater(partner.book.invite(), rejected);
        await expectLater(partner.book.people(), rejected);
        await expectLater(
          partner.book.revoke(people.members.first.id),
          rejected,
        );
        await expectLater(partner.book.stopSharing(), rejected);
        await partner.book.leave();
        expect(partner.book.events.single.shared, isFalse);
        expect((await owner.book.people()).members.single.owner, isTrue);
      },
    );

    test(
      'a failed device write during join leaves no orphan membership',
      () async {
        final saved = partner.disk;
        partner.rejectWrites = true;
        await expectLater(join(), throwsA(isA<EventFailure>()));
        expect(partner.disk == saved, isTrue);
        expect(partner.book.active.shared, isFalse);
        expect((await owner.book.people()).members.single.owner, isTrue);
        partner.rejectWrites = false;
        await join();
        expect(partner.book.active.shared, isTrue);
      },
    );

    test(
      'offline changes survive restart and merge with a newer host revision',
      () async {
        await join();
        partner.book.pause(true);
        partner.plan.saveNote(_note('Keep after restart'));
        await partner.plan.saved;
        expect(partner.status, EventSync.pending);
        owner.plan.setBudget(6100, 'USD');
        await owner.uploaded();
        expect(partner.plan.budget, 5000);
        expect(owner.plan.notes, isEmpty);

        await partner.restart();
        expect(partner.plan.notes.single.body, 'Keep after restart');
        await partner.until(
          () => partner.status == EventSync.live && partner.plan.budget == 6100,
          'the rebased budget',
        );
        await owner.until(() => owner.plan.notes.isNotEmpty, 'the queued note');
        expect(owner.plan.exportJson(), partner.plan.exportJson());
        await owner.restart();
        await owner.uploaded();
        expect(owner.book.hasHost, isTrue);
        expect(owner.book.active.owner, isTrue);
        expect(owner.plan.exportJson(), partner.plan.exportJson());
      },
    );

    test('stopping sharing cannot remove a newer unseen edit', () async {
      await join();
      owner.book.editing(true);
      partner.plan.setBudget(8000, 'USD');
      await partner.uploaded();
      await expectLater(owner.book.stopSharing(), throwsA(isA<EventFailure>()));
      expect(owner.book.active.shared, isTrue);
      owner.book.editing(false);
      await owner.until(() => owner.plan.budget == 8000, 'the latest budget');
      await owner.book.stopSharing();
      expect(owner.book.active.shared, isFalse);
      expect(owner.plan.budget, 8000);
    });

    test('both devices queue offline edits through a real host outage', () async {
      await join();
      await owner.sees([owner, partner]);
      await partner.sees([owner, partner]);
      await host.stop();
      partner.plan.saveNote(_note('Written offline'));
      owner.plan.setBudget(8250, 'USD');
      for (final device in [owner, partner]) {
        await device.plan.saved;
        await device.until(
          () => device.status == EventSync.offline,
          'a connection failure',
        );
        expect(device.plan.storageError, isNull);
        expect(device.book.activeNow, isNull);
      }

      // The server has a new port, but retains its pinned certificate and data.
      final replacement = await _startHost(previous: host.data);
      await owner.book.updateHost(replacement.code);
      await owner.uploaded();
      await partner.book.updateAddress(owner.book.hostUrl!);
      await partner.uploaded();
      await owner.until(() => owner.plan.notes.isNotEmpty, 'the offline note');
      await owner.sees([owner, partner]);
      await partner.sees([owner, partner]);
      expect(partner.plan.budget, 8250);
      expect(owner.plan.notes.single.body, 'Written offline');
      expect(partner.plan.exportJson(), owner.plan.exportJson());
    });

    test('an open editor cannot overwrite a newer value and can keep a private copy', () async {
      await join();
      partner.book.editing(true);
      owner.plan.setBudget(6000, 'USD');
      await owner.uploaded();
      expect(partner.plan.budget, 5000);
      partner.plan.setBudget(4200, 'USD');
      partner.plan.selectDisplayCurrency('GBP');
      await partner.plan.saved;
      partner.book.editing(false);
      await partner.until(
        () => partner.status == EventSync.conflict,
        'the budget conflict',
      );
      expect(partner.plan.budget, 4200);
      expect(owner.plan.budget, 6000);
      await partner.book.resolve(keepLocal: true);
      expect(partner.status, EventSync.live);
      expect(partner.plan.budget, 6000);
      await partner.restart();
      expect(partner.plan.displayCurrencyCode, 'GBP');
      final copy = partner.book.events.singleWhere(
        (e) => e.store.budget == 4200,
      );
      expect(copy.shared, isFalse);
      expect(copy.store.weddingName, contains('local copy'));
      expect(copy.store.events.single.title, copy.store.weddingName);
      partner.plan.saveNote(_note('Live again'));
      await partner.uploaded();
      await owner.until(() => owner.plan.notes.isNotEmpty, 'the next edit');
      expect(copy.store.notes, isEmpty);
      expect(owner.book.events, hasLength(2));
    });

    test(
      'revoking a device blocks live reads and writes across restarts',
      () async {
        await join();
        final member = (await owner.book.people()).members.singleWhere(
          (m) => !m.owner,
        );
        await owner.book.revoke(member.id);
        await partner.until(
          () => partner.status == EventSync.denied,
          'revocation',
        );
        await partner.restart();
        expect(partner.status, EventSync.denied);
        owner.plan.saveNote(_note('After removal'));
        await owner.uploaded();
        partner.plan.setBudget(100, 'USD');
        await partner.plan.saved;
        expect(partner.plan.storageError, isNotNull);
        expect(partner.plan.notes, isEmpty);
        expect(owner.plan.budget, 5000);
        await partner.book.leave();
        expect(partner.book.events.single.shared, isFalse);
        await join();
        expect(partner.plan.exportJson(), owner.plan.exportJson());
        await owner.book.stopSharing();
        await partner.until(
          () => partner.status == EventSync.denied,
          'the owner ending sharing',
        );
        expect(owner.book.active.shared, isFalse);
        expect(owner.plan.notes.single.body, 'After removal');
      },
    );
  }, skip: _prerequisite());
}
