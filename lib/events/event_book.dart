import 'dart:async';
import 'dart:convert';
import 'dart:math' show Random;

import 'package:flutter/foundation.dart';

import '../planner.dart';
import 'event_api.dart';
import 'merge.dart';

export 'event_api.dart' show EventFailure;

part 'event_presence.dart';
part 'event_sync.dart';

enum EventSync {
  local,
  connecting,
  live,
  pending,
  offline,
  conflict,
  denied,
  error,
}

class EventInvite {
  const EventInvite(this.code, this.expiresAt);
  final String code;
  final DateTime expiresAt;
}

class EventMember {
  const EventMember(this.id, this.name, this.owner);
  factory EventMember._read(Json m) =>
      EventMember(m['id'] as String, m['name'] as String, m['owner'] as bool);
  final String id, name;
  final bool owner;
}

class EventPeople {
  const EventPeople(this.members, this.pending);
  final List<EventMember> members;
  final bool pending;
}

/// Only this device's private library stores credentials and the common
/// ancestor needed to replay offline changes. Neither travels in a plan.
class _Record {
  _Record(this.plan, {this.access, this.base, this.denied = false});
  final String plan;
  late final String content = sharedContent(plan);
  final EventAccess? access;
  final RemotePlan? base;
  final bool denied;
  bool get dirty => base != null && content != base!.plan;

  Json encode(String id) => {
    'id': id,
    'plan': jsonDecode(plan),
    if (access != null)
      'access': {
        ...access!.json,
        'revision': base!.revision,
        if (dirty) 'base': jsonDecode(base!.plan),
        if (denied) 'denied': true,
      },
  };

  factory _Record.read(Json data) {
    final plan =
        (PlannerStore()..restore(jsonEncode(data['plan']), persist: false))
            .exportJson();
    final access = data['access'] as Json?;
    if (access == null) return _Record(plan);
    final base = RemotePlan.read({
      'revision': access['revision'],
      'plan': access['base'] ?? data['plan'],
    });
    return _Record(
      plan,
      access: EventAccess.read(EventHost.read(access), access),
      base: base,
      denied: access['denied'] == true,
    );
  }
}

class EventEntry {
  EventEntry._(this.id, this._record, EventBook book) {
    store = PlannerStore(writer: (snapshot) => book._edited(this, snapshot))
      ..restore(_record.plan, persist: false);
    status = _record.denied
        ? EventSync.denied
        : shared
        ? EventSync.connecting
        : EventSync.local;
  }
  final String id;
  late final PlannerStore store;
  _Record _record;
  bool get shared => _record.access != null;
  bool get owner => _record.access?.owner ?? false;
  String? get serverUrl => _record.access?.host.url;
  bool get pinned => _record.access?.host.pin != null;
  late EventSync status;
  String? error;
  EventApi? _request;
  bool _uploading = false;
  Timer? _timer;
  int _generation = 0, _failures = 0;
  RemotePlan? _conflict;

  void _cancel() {
    _generation++;
    _timer?.cancel();
    _request?.close();
    _request = null;
    _uploading = false;
  }
}

class EventBook extends ChangeNotifier {
  EventBook._(this._write);
  final PlanWriter _write;
  List<EventEntry> _events = [];
  late EventEntry _active;
  EventEntry get active => _active;
  List<EventEntry> get events => List.unmodifiable(_events);
  AccessCode? _host;
  bool get hasHost => _host != null;
  String? get hostUrl => _host?.host.url;
  Future<void> _tail = Future.value();
  bool _closed = false, _paused = false, _editing = false;
  bool _libraryFormat = false;
  bool _visible = true;
  _PresenceSession? _presence;

  /// Only for the event on screen. Null while the roster is unavailable.
  List<EventMember>? get activeNow => _presence?.members;
  String? get currentMemberId => active._record.access?.memberId;

  static Future<EventBook> open({
    required String? raw,
    required PlanWriter write,
    String? ownerSetup,
    bool visible = true,
  }) async {
    final book = EventBook._(write).._visible = visible;
    final data = raw == null ? null : jsonDecode(raw) as Json;
    if (data == null || data['version'] == 1) {
      final plan = data == null
          ? PlannerStore.sample()
          : (PlannerStore()..restore(raw!, persist: false));
      book._active = EventEntry._('original', _Record(plan.exportJson()), book);
      book._events = [book._active];
      if (raw == null) {
        book.active.store.retrySave();
        await book.active.store.saved;
      }
    } else {
      if (data['eventLibrary'] != 1) {
        throw const FormatException('Unknown event library');
      }
      book._libraryFormat = true;
      final ids = <String>{};
      for (final row in (data['events'] as List).cast<Json>()) {
        final id = row['id'] as String;
        if (id.isEmpty || !ids.add(id)) {
          throw const FormatException('Invalid event identifier');
        }
        book._events.add(EventEntry._(id, _Record.read(row), book));
      }
      book._active = book._events.singleWhere((e) => e.id == data['active']);
      if (data['host'] != null) {
        book._host = AccessCode.read(data['host'] as Json, 'createKey');
      }
    }
    // An installation can be provisioned locally by its owner. Nothing in
    // the executable, event backup, or invite contains this setup code.
    if (book._host == null &&
        ownerSetup != null &&
        data?['eventLibrary'] == null) {
      try {
        book._host = AccessCode.parse(ownerSetup, setup: true);
      } on EventFailure {
        // A damaged optional setup file must never block opening a plan.
      }
    }
    for (final entry in book._events) {
      book._schedule(entry);
    }
    book._syncPresence();
    return book;
  }

  // All events use one atomic library write. A pending write for a previous
  // tab can update only its own record, never the newly selected event.
  Future<T> _serial<T>(Future<T> Function() work) {
    final result = _tail.then((_) => work());
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  Future<void> _commit({
    List<EventEntry>? entries,
    EventEntry? selected,
    EventEntry? change,
    _Record? next,
    AccessCode? host,
    bool replaceHost = false,
  }) async {
    final list = entries ?? _events, current = selected ?? _active;
    final setup = replaceHost ? host : _host;
    _Record snapshot(EventEntry e) => e == change ? next! : e._record;
    // Keep legacy single plans byte-compatible until the first library action.
    final legacy =
        !_libraryFormat &&
        list.length == 1 &&
        current.id == 'original' &&
        setup == null &&
        !replaceHost &&
        snapshot(current).access == null;
    final value = legacy
        ? snapshot(current).plan
        : jsonEncode({
            'eventLibrary': 1,
            'active': current.id,
            'events': [for (final item in list) snapshot(item).encode(item.id)],
            if (setup != null)
              'host': {...setup.host.json, 'createKey': setup.secret},
          });
    try {
      await _write(value);
    } catch (_) {
      throw const EventFailure(
        'Could not save the event library on this device. Check available storage and try again.',
      );
    }
    _events = list;
    _libraryFormat = !legacy;
    _active = current;
    _host = setup;
    if (change != null) change._record = next!;
  }

  void _notify() {
    if (_closed) return;
    _syncPresence();
    notifyListeners();
  }

  // Other events still receive saved edits in the background. Only the
  // selected, visible event gets a presence session.
  void _syncPresence() {
    final access =
        _visible &&
            !_paused &&
            !active._record.denied &&
            active.status != EventSync.offline
        ? active._record.access
        : null;
    if (identical(_presence?.access, access)) return;
    _presence?.close();
    _presence = access == null ? null : _PresenceSession(access, _notify);
  }

  void visible(bool value) {
    if (_closed || _visible == value) return;
    _visible = value;
    _notify();
  }

  Future<void> _edited(EventEntry entry, String plan) => _serial(() async {
    if (!_events.contains(entry) || entry._record.denied) {
      throw const EventFailure('This event is no longer available.');
    }
    final old = entry._record;
    await _commit(
      change: entry,
      next: _Record(plan, access: old.access, base: old.base),
    );
    // Navigation is saved locally without interrupting the live read or
    // creating a revision, even if a real edit is already in flight.
    if (entry.shared &&
        entry._conflict == null &&
        entry._record.content != old.content) {
      entry.status = EventSync.pending;
      // Finish a write already accepted by the server before uploading the
      // next edit. Cancelling its acknowledgement can create a false conflict.
      if (!entry._uploading) {
        _schedule(entry, delay: const Duration(milliseconds: 120));
      }
    }
    _notify();
  });

  Future<void> _ready(EventEntry e) async {
    // A late save from a closed editor cannot block switching away from a
    // revoked event or joining again with a fresh invite.
    if (e._record.denied) return;
    await e.store.saved;
    if (e.store.storageError != null) {
      throw const EventFailure(
        'Save your changes on this device before continuing.',
      );
    }
  }

  Future<void> select(String id) async {
    await _ready(active);
    await _serial(() async {
      final target = _events.where((e) => e.id == id).firstOrNull;
      if (target == null) throw const EventFailure('Event not found.');
      if (target != active) await _commit(selected: target);
      _notify();
    });
  }

  EventEntry _blank(String name, DateTime? date, double budget) {
    if (name.trim().isEmpty ||
        name.trim().length > 70 ||
        !budget.isFinite ||
        budget < 0 ||
        budget > 1e10) {
      throw const EventFailure('Enter an event name and a valid budget.');
    }
    final plan = PlannerStore()
      ..budget = budget
      ..setWedding(name.trim(), date);
    return EventEntry._(newId(), _Record(plan.exportJson()), this);
  }

  Future<void> create({
    required String name,
    DateTime? date,
    required double budget,
  }) async {
    await _ready(active);
    final entry = _blank(name, date, budget);
    await _serial(() async {
      await _commit(entries: [..._events, entry], selected: entry);
      _notify();
    });
  }

  Future<void> _remove(EventEntry entry) => _serial(() async {
    final list = [
      for (final e in _events)
        if (e != entry) e,
    ];
    if (list.isEmpty) list.add(_blank('My event', null, 0));
    await _commit(
      entries: list,
      selected: active == entry ? list.first : active,
    );
    entry._cancel();
    _notify();
  });

  Future<void> removeLocal(String id) async {
    final entry = _events.where((e) => e.id == id).firstOrNull;
    if (entry == null || entry.shared) {
      throw const EventFailure('Only private events can be removed here.');
    }
    await _remove(entry);
  }

  Future<void> forgetHost() => _serial(() async {
    await _commit(replaceHost: true);
    _notify();
  });

  String _device(String name) {
    if (name.trim().isEmpty || name.length > 100) {
      throw const EventFailure('Choose a device name.');
    }
    return name.trim();
  }

  Future<void> share({String? hostCode, required String device}) async {
    final e = active;
    await _ready(e);
    final setup = hostCode == null
        ? _host
        : AccessCode.parse(hostCode, setup: true);
    if (setup == null || e.shared) {
      throw const EventFailure(
        'Choose a private event and enter your host setup code.',
      );
    }
    final created = (await EventApi(setup.host).call(
      'POST',
      '/v1/events',
      token: setup.secret,
      body: {'device': _device(device), 'plan': jsonDecode(e._record.content)},
    ))!;
    final access = EventAccess.read(setup.host, created);
    final base = RemotePlan.read(created);
    try {
      await _serial(() async {
        if (!_events.contains(e) || e.shared) {
          throw const EventFailure('The event has changed. Please reopen it.');
        }
        await _commit(
          change: e,
          next: _Record(e._record.plan, access: access, base: base),
          host: setup,
          replaceHost: true,
        );
        _connected(e);
      });
    } catch (_) {
      // Do not leave a new cloud event behind when local storage is full.
      await _discardRemote(access);
      rethrow;
    }
  }

  Future<void> join({required String code, required String device}) async {
    await _ready(active);
    final invite = AccessCode.parse(code, setup: false);
    final joined = (await EventApi(invite.host).call(
      'POST',
      '/v1/join',
      body: {'device': _device(device), 'invite': invite.secret},
    ))!;
    final access = EventAccess.read(invite.host, joined);
    try {
      final remote = RemotePlan.read(joined);
      await _serial(() async {
        final previous = _events
            .where(
              (e) =>
                  e.serverUrl == access.host.url &&
                  e._record.access?.eventId == access.eventId,
            )
            .firstOrNull;
        if (previous != null && !previous._record.denied) {
          throw const EventFailure('This event is already on this device.');
        }
        final entry = EventEntry._(
          newId(),
          _Record(remote.onDevice(), access: access, base: remote),
          this,
        );
        await _commit(
          entries: [..._events.where((e) => e != previous), entry],
          selected: entry,
        );
        previous?._cancel();
        _connected(entry);
      });
    } catch (_) {
      await _discardRemote(access);
      rethrow;
    }
  }

  Future<void> _discardRemote(EventAccess a) async {
    try {
      await EventApi(a.host).call(
        'DELETE',
        a.owner ? a.path : '${a.path}/members/${a.memberId}',
        token: a.token,
      );
    } on EventFailure {
      /* The local failure remains the actionable error. */
    }
  }

  EventAccess _access({bool owner = false}) {
    final a = active._record.access;
    if (a == null || owner && !a.owner) {
      throw const EventFailure('Only the event owner can manage access.');
    }
    return a;
  }

  Future<EventInvite> invite() async {
    final a = _access(owner: true);
    final data = (await EventApi(a.host)
        .call('POST', '${a.path}/invites', token: a.token, body: {}))!;
    return EventInvite(
      a.host.invitation(data['invite'] as String),
      DateTime.parse(data['expiresAt'] as String).toLocal(),
    );
  }

  Future<EventPeople> people() async {
    final a = _access(owner: true);
    final data = (await EventApi(a.host)
        .call('GET', '${a.path}/members', token: a.token))!;
    return EventPeople([
      for (final m in (data['members'] as List).cast<Json>())
        EventMember._read(m),
    ], data['pending'] as bool);
  }

  Future<void> cancelInvite() async {
    final a = _access(owner: true);
    await EventApi(a.host).call('DELETE', '${a.path}/invites', token: a.token);
  }

  Future<void> revoke(String memberId) async {
    final a = _access(owner: true);
    if (!RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(memberId) ||
        memberId == a.memberId) {
      throw const EventFailure('Choose an editor to remove.');
    }
    await EventApi(a.host)
        .call('DELETE', '${a.path}/members/$memberId', token: a.token);
  }

  Future<void> leave() async {
    final e = active, a = _access();
    if (a.owner && !e._record.denied) {
      throw const EventFailure('Stop sharing before removing this event.');
    }
    if (!e._record.denied) {
      try {
        await EventApi(a.host)
            .call('DELETE', '${a.path}/members/${a.memberId}', token: a.token);
      } on EventFailure catch (error) {
        if (!error.denied) rethrow;
      }
    }
    await _remove(e);
  }

  Future<void> stopSharing() async {
    final e = active, a = _access(owner: true);
    await _ready(e);
    e._cancel();
    try {
      if (e._conflict != null) {
        throw const EventFailure(
          'Resolve the conflicting changes before stopping sharing.',
        );
      }
      try {
        await EventApi(a.host).call(
          'DELETE',
          '${a.path}?revision=${e._record.base!.revision}',
          token: a.token,
        );
      } on EventFailure catch (error) {
        if (error.status != 409) rethrow;
        throw const EventFailure(
          'Another device just saved changes. Close this panel, let the event sync, and review it before stopping sharing.',
        );
      }
      await _serial(() async {
        await _commit(change: e, next: _Record(e._record.plan));
        e._conflict = null;
        e.status = EventSync.local;
        e.error = null;
        _notify();
      });
    } finally {
      if (e.shared) _schedule(e);
    }
  }

  Future<void> updateHost(String code) async {
    final setup = AccessCode.parse(code, setup: true);
    final a = _access(owner: true);
    // An owner can only move a pinned connection to the same certificate.
    if (a.host.pin != setup.host.pin ||
        (a.host.pin == null && a.host.url != setup.host.url)) {
      throw const EventFailure('Use the original host for this event.');
    }
    await _move(setup.host, setup);
  }

  Future<void> updateAddress(String address) async {
    final pin = _access().host.pin;
    if (pin == null) throw const EventFailure('Use the original event host.');
    await _move(EventHost.read({'url': address.trim(), 'pin': pin}), null);
  }

  Future<void> _move(EventHost host, AccessCode? setup) async {
    final e = active, a = _access();
    await EventApi(host).call(
      'GET',
      '${a.path}?after=${e._record.base!.revision}',
      token: a.token,
    );
    await _serial(() async {
      await _commit(
        change: e,
        next: _Record(e._record.plan, access: a.at(host), base: e._record.base),
        host: setup,
        replaceHost: setup != null,
      );
      _connected(e);
    });
  }

  Future<void> retry() async {
    final e = active;
    if (e.store.storageError != null) {
      e.store.retrySave();
      await _ready(e);
    }
    if (!e.shared || e._record.denied || e._conflict != null) return;
    e.status = EventSync.connecting;
    _notify();
    _schedule(e);
  }

  Future<void> resolve({required bool keepLocal}) async {
    final e = active;
    await _ready(e);
    await _serial(() async {
      final remote = e._conflict;
      if (remote == null) {
        throw const EventFailure('No revision is waiting for review.');
      }
      final list = [..._events];
      if (keepLocal) {
        final saved = PlannerStore()..restore(e._record.plan, persist: false);
        final name = saved.weddingName;
        saved.setWedding(
          '${name.length > 55 ? name.substring(0, 55) : name} (local copy)',
          saved.weddingDate,
        );
        list.add(EventEntry._(newId(), _Record(saved.exportJson()), this));
      }
      final restored = remote.onDevice(e._record.plan);
      await _commit(
        change: e,
        next: _Record(restored, access: e._record.access, base: remote),
        entries: list,
      );
      e.store.restore(restored, persist: false);
      e._conflict = null;
      _connected(e);
    });
  }

  /// Suspended apps catch up using the saved revision on resume.
  void pause(bool value) {
    if (_paused == value) return;
    _paused = value;
    _notify();
    for (final entry in _events) {
      if (value) {
        entry._cancel();
      } else {
        _schedule(entry);
      }
    }
  }

  void editing(bool value) {
    if (_editing == value) return;
    _editing = value;
    if (!value) {
      for (final e in _events) {
        if (e.shared && e._request == null && e._timer?.isActive != true) {
          _schedule(e);
        }
      }
    }
  }

  @override
  void dispose() {
    _closed = true;
    _presence?.close();
    _presence = null;
    for (final entry in _events) {
      entry._cancel();
    }
    super.dispose();
  }
}
