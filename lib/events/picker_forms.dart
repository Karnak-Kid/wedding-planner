part of 'event_picker.dart';

class _CreateEvent extends StatefulWidget {
  const _CreateEvent({required this.book, required this.submit});
  final EventBook book;
  final _Action submit;
  @override
  State<_CreateEvent> createState() => _CreateEventState();
}

class _CreateEventState extends State<_CreateEvent> {
  final _name = TextEditingController();
  final _budget = TextEditingController();
  DateTime? _date;
  String? _nameError, _budgetError;

  @override
  void dispose() {
    _name.dispose();
    _budget.dispose();
    super.dispose();
  }

  Future<void> _chooseDate() async {
    final picked = await showPlannerDatePicker(
      context: context,
      helpText: 'Event date',
      initialDate: _date ?? DateTime.now(),
      firstDate: DateTime(1900),
      lastDate: DateTime(2200, 12, 31),
    );
    if (picked != null && mounted) setState(() => _date = picked);
  }

  void _save() {
    final name = _name.text.trim();
    final text = _budget.text.trim();
    final amount = text.isEmpty
        ? 0.0
        : double.tryParse(text.replaceAll(',', ''));
    final valid =
        text.isEmpty ||
        RegExp(r'^(?:\d{1,3}(?:,\d{3})+|\d+)(?:\.\d{1,2})?$').hasMatch(text);
    setState(() {
      _nameError = name.isEmpty ? 'Enter an event name.' : null;
      _budgetError =
          !valid || amount == null || !amount.isFinite || amount > 10000000000
          ? 'Use a number from 0 to 10,000,000,000 with up to two decimals.'
          : null;
    });
    if (_nameError != null || _budgetError != null) return;
    widget.submit(
      () => widget.book.create(name: name, budget: amount!, date: _date),
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const _Hint(
        'Start with a blank plan. Your event stays private until you share it.',
      ),
      const SizedBox(height: 22),
      TextField(
        key: const ValueKey('event-name'),
        controller: _name,
        textCapitalization: TextCapitalization.words,
        maxLength: 70,
        textInputAction: TextInputAction.next,
        decoration: InputDecoration(
          labelText: 'Event name',
          hintText: 'Garden reception',
          errorText: _nameError,
          counterText: '',
        ),
      ),
      const SizedBox(height: 18),
      TextField(
        key: const ValueKey('event-budget'),
        controller: _budget,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
          labelText: 'Budget target (USD)',
          hintText: '0.00',
          errorText: _budgetError,
          errorMaxLines: 4,
        ),
      ),
      const SizedBox(height: 14),
      Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: _chooseDate,
              icon: const Icon(Icons.calendar_today_outlined, size: 18),
              label: Text(
                _date == null
                    ? 'Set event date'
                    : DateFormat.yMMMMd().format(_date!),
              ),
            ),
          ),
          if (_date != null)
            IconButton(
              tooltip: 'Clear event date',
              onPressed: () => setState(() => _date = null),
              icon: const Icon(Icons.close_rounded, size: 20),
            ),
        ],
      ),
      const SizedBox(height: 8),
      const _Hint(
        'You can set a budget and date later. The date also appears in this event’s calendar.',
      ),
      const SizedBox(height: 24),
      _Primary('Create event', icon: Icons.add, onPressed: _save),
    ],
  );
}

class _AccessForm extends StatefulWidget {
  const _AccessForm({
    required this.book,
    required this.join,
    required this.submit,
  });
  final EventBook book;
  final bool join;
  final _Action submit;

  @override
  State<_AccessForm> createState() => _AccessFormState();
}

class _AccessFormState extends State<_AccessForm> {
  final _code = TextEditingController();
  final _device = TextEditingController();
  bool _switchHost = false;
  String? _nameError;

  @override
  void dispose() {
    _code.dispose();
    _device.dispose();
    super.dispose();
  }

  bool get _askCode => widget.join || !widget.book.hasHost || _switchHost;

  void _connect() {
    final device = _device.text.trim();
    if (device.isEmpty) {
      setState(() => _nameError = 'Name this device for the access list.');
      return;
    }
    setState(() => _nameError = null);
    final code = _code.text.trim();
    widget.submit(
      () => widget.join
          ? widget.book.join(code: code, device: device)
          : widget.book.share(hostCode: _askCode ? code : null, device: device),
    );
  }

  Future<void> _forget() async {
    final ok = await confirmPlannerAction(
      context,
      title: 'Forget this host?',
      message: 'You’ll need its setup code to share another event here. Existing events keep their connections.',
      confirm: 'Forget host',
    );
    if (mounted && ok) {
      _code.clear();
      widget.submit(widget.book.forgetHost);
    }
  }

  @override
  Widget build(BuildContext context) {
    final join = widget.join;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (join)
          const _Hint(
            'Paste the single-use code from the event owner to edit this event together. Your other events stay private.',
          )
        else ...[
          const _Hint(
            'This host will store a copy of this event, including guests, photos and notes. Invite editors after you connect.',
          ),
          if (widget.book.hasHost) ...[
            const SizedBox(height: 16),
            Text(
              '${widget.book.hostUrl}',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            Wrap(
              spacing: 8,
              children: [
                TextButton(
                  onPressed: () {
                    _code.clear();
                    setState(() => _switchHost = !_switchHost);
                  },
                  child: Text(
                    _switchHost ? 'Use saved host' : 'Use another host',
                  ),
                ),
                TextButton(
                  onPressed: _forget,
                  child: const Text('Forget host'),
                ),
              ],
            ),
          ],
        ],
        if (_askCode) ...[
          const SizedBox(height: 20),
          _CodeField(controller: _code, setup: !join),
        ],
        const SizedBox(height: 20),
        TextField(
          key: const ValueKey('event-device'),
          controller: _device,
          textCapitalization: TextCapitalization.words,
          maxLength: 100,
          textInputAction: TextInputAction.done,
          decoration: InputDecoration(
            labelText: 'Device name',
            hintText: 'Sam’s phone',
            helperText:
                'Others in this event see this name when you have it open.',
            helperMaxLines: 4,
            counterText: '',
            errorText: _nameError,
            errorMaxLines: 4,
          ),
        ),
        const SizedBox(height: 20),
        const _Hint('Changes sync whenever your device can reach the host.'),
        const SizedBox(height: 20),
        _Primary(
          join ? 'Join event' : 'Start sharing',
          icon: join ? Icons.link_rounded : Icons.cloud_upload_outlined,
          onPressed: _connect,
        ),
      ],
    );
  }
}

class _CodeField extends StatefulWidget {
  const _CodeField({required this.controller, required this.setup});
  final TextEditingController controller;
  final bool setup;
  @override
  State<_CodeField> createState() => _CodeFieldState();
}

class _CodeFieldState extends State<_CodeField> {
  String? _pasteError;

  Future<void> _paste() async {
    try {
      final value = await Clipboard.getData(Clipboard.kTextPlain);
      if (!mounted) return;
      if (value?.text?.trim().isNotEmpty == true) {
        widget.controller.text = value!.text!.trim();
        setState(() => _pasteError = null);
        return;
      }
    } catch (_) {
      // Manual paste is available when the OS blocks clipboard reads.
    }
    if (mounted) {
      setState(() => _pasteError = 'Paste the code directly into the field.');
    }
  }

  String? _destination(String text) {
    if (text.length < 4) return null;
    try {
      return AccessCode.parse(text, setup: widget.setup).host.url;
    } on EventFailure {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      TextField(
        key: ValueKey(widget.setup ? 'event-host-code' : 'event-invite-code'),
        controller: widget.controller,
        autocorrect: false,
        enableSuggestions: false,
        obscureText: true,
        enableIMEPersonalizedLearning: false,
        textInputAction: TextInputAction.next,
        onChanged: (_) {
          if (_pasteError != null) setState(() => _pasteError = null);
        },
        decoration: InputDecoration(
          labelText: widget.setup ? 'Host setup code' : 'Invite code',
          hintText: widget.setup ? 'EA1.…' : 'EV1.…',
          errorText: _pasteError,
          errorMaxLines: 4,
          suffixIcon: IconButton(
            tooltip: 'Paste code',
            onPressed: _paste,
            icon: const Icon(Icons.content_paste_rounded, size: 20),
          ),
        ),
      ),
      const SizedBox(height: 8),
      _Hint(
        widget.setup
            ? 'Use the private EA1 code from your host. Never send this code to an editor.'
            : 'Ask for an EV1 invite code. Only accept invitations from people you trust.',
      ),
      ValueListenableBuilder(
        valueListenable: widget.controller,
        builder: (_, value, _) {
          final destination = _destination(value.text);
          return destination == null
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'Connect to $destination',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                );
        },
      ),
    ],
  );
}
