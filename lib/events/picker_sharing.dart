part of 'event_picker.dart';

class _Sharing extends StatelessWidget {
  const _Sharing({
    super.key,
    required this.book,
    required this.run,
    required this.leave,
  });
  final EventBook book;
  final _Action run, leave;

  Future<void> _disconnect(BuildContext context) async {
    final entry = book.active;
    final denied = entry.status == EventSync.denied;
    final owner = entry.owner && !denied;
    final action = owner
        ? 'Stop sharing'
        : denied
        ? 'Remove from device'
        : 'Leave event';
    final confirmed = await confirmPlannerAction(
      context,
      title: '$action?',
      message: owner
          ? 'This removes the event from the host and ends live access for all editors. Your plan stays on this device. Editors may still have previously saved copies.'
          : 'This removes “${entry.store.weddingName}” from this device, including any unsynced changes. You’ll need a new invite to join again.',
      confirm: action,
    );
    if (!confirmed || !context.mounted) return;
    if (owner) {
      await run(book.stopSharing);
    } else {
      await leave(book.leave);
    }
  }

  @override
  Widget build(BuildContext context) {
    final event = book.active;
    final denied = event.status == EventSync.denied;
    final conflict = event.status == EventSync.conflict;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(event.store.weddingName, style: titleStyle(24)),
        const SizedBox(height: 10),
        if (!event.shared)
          _AccessForm(book: book, join: false, submit: run)
        else ...[
          _SyncDetails(book: book, run: run),
          const SizedBox(height: 18),
          // Owners can still revoke a device while resolving a conflict.
          if (!denied && (!conflict || event.owner)) ...[
            if (event.owner)
              _Members(book: book, run: run)
            else
              const _Hint(
                'You can edit this event. Only the event owner can invite more devices and manage access.',
              ),
            const Divider(height: 28),
          ],
          if (!denied) _Connection(book: book, run: run),
          if (!conflict)
            TextButton.icon(
              onPressed: () => _disconnect(context),
              style: TextButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.error,
              ),
              icon: Icon(
                event.owner && !denied
                    ? Icons.link_off_rounded
                    : Icons.logout_rounded,
                size: 18,
              ),
              label: Text(
                denied
                    ? 'Remove from device'
                    : event.owner
                    ? 'Stop sharing'
                    : 'Leave event',
              ),
            ),
        ],
      ],
    );
  }
}

class _SyncDetails extends StatelessWidget {
  const _SyncDetails({required this.book, required this.run});
  final EventBook book;
  final _Action run;

  Future<void> _discard(BuildContext context) async {
    final ok = await confirmPlannerAction(
      context,
      title: 'Discard your local changes?',
      message: 'This replaces the plan on this device with the shared version. You can keep both by saving a private copy instead.',
      confirm: 'Discard changes',
    );
    if (context.mounted && ok) await run(() => book.resolve(keepLocal: false));
  }

  @override
  Widget build(BuildContext context) {
    final event = book.active;
    final active = event.status == EventSync.live;
    final color = active ? InkColors.sage : InkColors.plum;
    final text = switch (event.status) {
      EventSync.conflict => 'You and another editor changed the same details. Keep both versions by saving your changes as a separate private event and opening the shared version.',
      EventSync.denied =>
        event.owner
            ? 'The host no longer recognizes this device as the owner of this event.'
            : 'This device no longer has access. Ask the owner for another invite to reconnect.',
      EventSync.pending => 'This device still has changes to send.',
      EventSync.offline ||
      EventSync.error => event.error ?? 'Check your connection and try again.',
      _ => null,
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        color: active ? const Color(0xffe8eee8) : InkColors.pale,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  active ? Icons.cloud_done_outlined : Icons.cloud_outlined,
                  size: 19,
                  color: color,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${event.owner ? 'Owner' : 'Editor'} · ${_statusFor(event)}',
                    style: TextStyle(color: color, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            if (text != null) ...[const SizedBox(height: 8), Text(text)],
            if (event.status == EventSync.conflict) ...[
              const SizedBox(height: 14),
              _Primary(
                'Keep both versions',
                icon: Icons.copy_all_outlined,
                onPressed: () => run(() => book.resolve(keepLocal: true)),
              ),
              TextButton(
                onPressed: () => _discard(context),
                child: const Text('Discard local changes'),
              ),
            ],
            if (event.status == EventSync.offline ||
                event.status == EventSync.error)
              TextButton.icon(
                onPressed: () => run(book.retry),
                icon: const Icon(Icons.refresh_rounded, size: 19),
                label: const Text('Retry sync'),
              ),
          ],
        ),
      ),
    );
  }
}

class _Members extends StatefulWidget {
  const _Members({required this.book, required this.run});
  final EventBook book;
  final _Action run;
  @override
  State<_Members> createState() => _MembersState();
}

class _MembersState extends State<_Members> {
  EventPeople? _people;
  EventInvite? _invite;
  bool _copied = false;
  bool _showCode = false;
  String? _error;
  Timer? _refresh;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    _refresh?.cancel();
    super.dispose();
  }

  // An invitation can be accepted while this panel is open. Drop the code
  // as soon as the host reports it used, or its lifetime expires.
  Future<void> _reload() async {
    _refresh?.cancel();
    final serial = ++_request;
    try {
      final people = await widget.book.people();
      if (!mounted || serial != _request) return;
      setState(() {
        _error = null;
        _people = people;
        if (!people.pending ||
            (_invite?.expiresAt.isBefore(DateTime.now()) ?? false)) {
          _invite = null;
        }
      });
      if (people.pending) {
        _refresh = Timer(const Duration(seconds: 5), _reload);
      }
    } catch (error) {
      if (!mounted || serial != _request) return;
      setState(
        () => _error = error is EventFailure
            ? error.message
            : 'Couldn’t load the access list.',
      );
    }
  }

  Future<void> _create(BuildContext context) async {
    if (_people?.pending == true) {
      final replace = await confirmPlannerAction(
        context,
        title: 'Replace the invite?',
        message: 'Your previous unused code will stop working.',
        confirm: 'Replace invite',
      );
      if (!mounted || !replace) return;
    }
    await widget.run(() async {
      final result = await widget.book.invite();
      if (!mounted) return;
      setState(() {
        _invite = result;
        _copied = false;
        _showCode = false;
      });
      unawaited(_reload());
    });
  }

  Future<void> _cancel() => widget.run(() async {
    await widget.book.cancelInvite();
    if (!mounted) return;
    setState(() => _invite = null);
    await _reload();
  });

  Future<void> _copy() async {
    final invite = _invite;
    if (invite == null) return;
    if (invite.expiresAt.isBefore(DateTime.now())) {
      await _reload();
      return;
    }
    try {
      await Clipboard.setData(ClipboardData(text: invite.code));
      if (mounted && _invite == invite) setState(() => _copied = true);
    } catch (_) {
      if (mounted && _invite == invite) setState(() => _showCode = true);
    }
  }

  Future<void> _revoke(EventMember member) async {
    final ok = await confirmPlannerAction(
      context,
      title: 'Remove access?',
      message:
          '“${member.name}” will stop receiving updates and can no longer edit the shared plan. This cannot erase previously saved copies.',
      confirm: 'Remove access',
    );
    if (!mounted || !ok) return;
    await widget.run(() async {
      await widget.book.revoke(member.id);
      if (mounted) await _reload();
    });
  }

  @override
  Widget build(BuildContext context) {
    final invite = _invite;
    final pending = _people?.pending == true;
    final active = {
      for (final m in widget.book.activeNow ?? const <EventMember>[]) m.id,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Invite an editor', style: titleStyle(21)),
        const SizedBox(height: 6),
        const _Hint(
          'Anyone with this one-time code can view and edit this event. Send it privately.',
        ),
        const SizedBox(height: 14),
        if (invite != null) ...[
          _Primary(
            _copied ? 'Invite code copied' : 'Copy invite code',
            icon: _copied ? Icons.check_rounded : Icons.content_copy_rounded,
            onPressed: _copy,
          ),
          const SizedBox(height: 8),
          _Hint(
            'Expires at ${TimeOfDay.fromDateTime(invite.expiresAt.toLocal()).format(context)}. Ask your partner to open My events and choose Join event.',
          ),
          if (_showCode)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: SelectableText(invite.code),
            ),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 12,
            children: [
              TextButton(
                onPressed: () => setState(() => _showCode = !_showCode),
                child: Text(_showCode ? 'Hide code' : 'Show code'),
              ),
              TextButton(
                onPressed: _cancel,
                child: const Text('Cancel invite'),
              ),
            ],
          ),
        ] else if (_people != null) ...[
          if (pending) ...[
            const _Hint(
              'There’s already an unused invite. You can replace it if you need a new code.',
            ),
            const SizedBox(height: 12),
          ],
          _Primary(
            pending ? 'Replace invite' : 'Create invite',
            icon: Icons.person_add_alt_1_outlined,
            onPressed: () => _create(context),
          ),
          if (pending)
            TextButton(onPressed: _cancel, child: const Text('Cancel invite')),
        ] else if (_error == null)
          const LinearProgressIndicator(),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(child: Text('Devices with access', style: titleStyle(21))),
            IconButton(
              tooltip: 'Refresh access list',
              onPressed: _reload,
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        if (_error != null) Semantics(liveRegion: true, child: _Hint(_error!)),
        if (_people != null)
          Material(
            color: InkColors.surface,
            borderRadius: BorderRadius.circular(14),
            child: Column(
              children: [
                for (final member in _people!.members)
                  ListTile(
                    title: Text(member.name),
                    subtitle: Text(
                      [
                        member.owner ? 'Owner' : 'Editor',
                        if (active.contains(member.id)) 'Active now',
                      ].join(' · '),
                    ),
                    trailing: member.owner
                        ? null
                        : IconButton(
                            tooltip: 'Remove ${member.name}',
                            onPressed: () => _revoke(member),
                            icon: const Icon(
                              Icons.person_remove_alt_1_outlined,
                            ),
                          ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _Connection extends StatefulWidget {
  const _Connection({required this.book, required this.run});
  final EventBook book;
  final _Action run;
  @override
  State<_Connection> createState() => _ConnectionState();
}

class _ConnectionState extends State<_Connection> {
  final _code = TextEditingController();
  late final _address = TextEditingController(
    text: widget.book.active.serverUrl,
  );
  bool _useCode = false;

  @override
  void dispose() {
    _code.dispose();
    _address.dispose();
    super.dispose();
  }

  void _apply() => widget.run(() async {
    if (_useCode || !widget.book.active.pinned) {
      await widget.book.updateHost(_code.text.trim());
    } else {
      await widget.book.updateAddress(_address.text.trim());
    }
    if (!mounted) return;
    _code.clear();
    _address.text = widget.book.active.serverUrl ?? '';
    setState(() => _useCode = false);
  });

  @override
  Widget build(BuildContext context) {
    final event = widget.book.active;
    return ExpansionTile(
      title: const Text('Connection details'),
      tilePadding: EdgeInsets.zero,
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      childrenPadding: const EdgeInsets.only(bottom: 12),
      children: [
        SelectableText(event.serverUrl ?? ''),
        if (event.pinned || event.owner) ...[
          const SizedBox(height: 12),
          _Hint(
            event.pinned
                ? 'If this host moved, enter its new address. Only use details you trust.'
                : 'If the setup code changed, paste the new code for this host.',
          ),
          const SizedBox(height: 18),
          if (_useCode || !event.pinned)
            _CodeField(controller: _code, setup: true)
          else
            TextField(
              controller: _address,
              autocorrect: false,
              enableSuggestions: false,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(labelText: 'Host address'),
            ),
          if (event.pinned && event.owner)
            TextButton(
              onPressed: () {
                _code.clear();
                setState(() => _useCode = !_useCode);
              },
              child: Text(_useCode ? 'Use an address' : 'Use a new setup code'),
            ),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: _apply,
            child: const Text('Update connection'),
          ),
        ],
      ],
    );
  }
}
