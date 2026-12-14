part of 'event_book.dart';

/// One visible window or browser tab. A new random ID on each activation
/// keeps a delayed departure from closing a newer session for the same device.
class _PresenceSession {
  _PresenceSession(this.access, this.changed) {
    _timer = Timer(Duration.zero, _poll);
  }

  final EventAccess access;
  final VoidCallback changed;
  List<EventMember>? members;
  final String _id = _newSession();
  EventApi? _request;
  Timer? _timer;
  String? _version;
  int _failures = 0;
  bool _closed = false;
  bool _started = false;

  static String _newSession() {
    final random = Random.secure();
    return List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  String get _path => '${access.path}/presence';

  Future<void> _poll() async {
    if (_closed) return;
    _started = true;
    final api = _request = EventApi(access.host);
    var delay = Duration.zero;
    try {
      final data = await api.call(
        'POST',
        _path,
        token: access.token,
        poll: _version != null,
        body: {
          'session': _id,
          if (_version != null) ...{'after': _version, 'wait': 20},
        },
      );
      if (_closed) return;
      final version = data?['version'];
      if (version is! String || version.isEmpty) throw const FormatException();
      final next = (data!['members'] as List)
          .cast<Json>()
          .map(EventMember._read)
          .toList();
      if (!next.any((m) => m.id == access.memberId)) {
        throw const FormatException();
      }
      _failures = 0;
      if (_version != version) {
        _version = version;
        members = List.unmodifiable(next);
        changed();
      }
    } catch (error) {
      if (_closed) return;
      // Presence is optional on older hosts. Never mark edits unsaved or
      // block plan synchronization because the roster could not be read.
      _version = null;
      if (members != null) {
        members = null;
        changed();
      }
      _failures++;
      delay = Duration(
        seconds: error is EventFailure && error.status == 404
            ? 120
            : 1 << _failures.clamp(1, 5),
      );
    } finally {
      api.close();
      _request = null;
      if (!_closed) _timer = Timer(delay, _poll);
    }
  }

  void close() {
    _closed = true;
    _timer?.cancel();
    _request?.close();
    if (_started) unawaited(_leave());
  }

  Future<void> _leave() async {
    try {
      await EventApi(access.host)
          .call('DELETE', '$_path/$_id', token: access.token);
    } on EventFailure {
      // A closed browser or disconnected phone can miss this request. The
      // server expires a session 45 seconds after its last heartbeat.
    }
  }
}
