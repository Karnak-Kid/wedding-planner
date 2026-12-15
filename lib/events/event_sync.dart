part of 'event_book.dart';

extension _EventSync on EventBook {
  void _connected(EventEntry entry) {
    entry._failures = 0;
    entry.error = null;
    final status = entry._record.dirty ? EventSync.pending : EventSync.live;
    entry.status = status;
    _notify();
    _schedule(entry);
  }

  // A live event has one outstanding read. A local save interrupts that
  // read immediately. Only the current request may apply a response.
  void _schedule(EventEntry entry, {Duration delay = Duration.zero}) {
    entry._cancel();
    if (_closed ||
        _paused ||
        !entry.shared ||
        entry._record.denied ||
        entry._conflict != null ||
        !_events.contains(entry)) {
      return;
    }
    final generation = entry._generation;
    entry._timer = Timer(delay, () => _sync(entry, generation));
  }

  Future<void> _sync(EventEntry e, int generation) async {
    bool valid() => !_closed && generation == e._generation;
    if (!valid()) return;
    final before = e._record;
    final access = before.access!, base = before.base!;
    final api = e._request = EventApi(access.host);
    try {
      final push = before.dirty;
      e._uploading = push;
      final wait = e.status == EventSync.live ? 20 : 0;
      final data = push
          ? await api.call(
              'PUT',
              access.path,
              token: access.token,
              allowConflict: true,
              body: {
                'plan': jsonDecode(before.content),
                'revision': base.revision,
              },
            )
          : await api.call(
              'GET',
              '${access.path}?after=${base.revision}&wait=$wait',
              token: access.token,
              poll: wait > 0,
            );
      if (!valid()) return;
      if (data != null) {
        final ack = push && !data.containsKey('plan');
        final remote = ack
            ? RemotePlan(data['revision'] as int, before.content)
            : RemotePlan.read(data);
        if (remote.revision <= base.revision) throw const FormatException();
        // Applying incoming data under an open form would let a stale
        // submission overwrite another editor's newer fields.
        if (!ack && _editing && active == e) return;
        await _serial(() async {
          if (!valid() ||
              !ack && (e.store.saving || e.store.storageError != null)) {
            return;
          }
          if (!ack && _editing && active == e) return;
          final latest = e._record;
          String merged;
          try {
            merged = ack || remote.plan == base.plan
                ? latest.plan
                : !latest.dirty
                ? remote.onDevice(latest.plan)
                : mergeEventPlans(
                    base: base.plan,
                    local: latest.plan,
                    remote: remote.plan,
                  );
          } on EventConflict {
            e._conflict = remote;
            e.status = EventSync.conflict;
            _notify();
            return;
          }
          await _commit(
            change: e,
            next: _Record(merged, access: access, base: remote),
          );
          // A local edit could have started while the device was writing.
          // Its queued save must still merge against the old common base.
          if (e.store.saving ||
              e.store.storageError != null ||
              (!ack && _editing && active == e)) {
            if (!ack) e._record = latest;
            return;
          }
          if (merged != latest.plan) e.store.restore(merged, persist: false);
          _notify();
        });
      }
      if (!valid() || e._conflict != null) return;
      if (e.store.storageError != null) {
        e.status = EventSync.error;
        e.error = 'Save your local changes before syncing.';
        _notify();
        return;
      }
      if (e.store.saving || (_editing && active == e && data != null)) {
        _schedule(e, delay: const Duration(seconds: 1));
        return;
      }
      if (e.status != EventSync.live || data != null) {
        _connected(e);
      } else {
        _schedule(e);
      }
    } catch (error) {
      if (!valid()) return;
      if (error is EventFailure && error.denied) {
        await _serial(() async {
          if (!valid()) return;
          final denied = _Record(
            e._record.plan,
            access: access,
            base: base,
            denied: true,
          );
          try {
            await _commit(change: e, next: denied);
          } on EventFailure {
            e._record = denied;
          }
          e.status = EventSync.denied;
          e.error = 'This device no longer has access.';
          _notify();
        });
        return;
      }
      e.status = error is EventFailure && error.status == null
          ? EventSync.offline
          : EventSync.error;
      e.error = error is EventFailure
          ? error.message
          : 'This update could not be read. Your local changes are preserved.';
      _notify();
      e._failures++;
      _schedule(e, delay: Duration(seconds: 1 << e._failures.clamp(0, 5)));
    } finally {
      api.close();
      if (identical(e._request, api)) {
        e._request = null;
        e._uploading = false;
      }
    }
  }
}
