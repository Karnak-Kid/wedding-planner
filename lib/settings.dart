import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import 'design.dart';
import 'mobile.dart';
import 'plan_files.dart';
import 'planner.dart';

Future<void> showPlannerSettings(
  BuildContext context,
  PlannerStore store, {
  bool eventMode = false,
  bool shared = false,
  Future<String?> Function() pickFile = pickPlanFile,
  Future<bool> Function(String) exportFile = exportPlanFile,
}) => showPlannerEditor<void>(
  context: context,
  barrierDismissible: true,
  builder: (_) => _PlannerSettings(
    store: store,
    messenger: ScaffoldMessenger.maybeOf(context),
    eventMode: eventMode,
    shared: shared,
    pickFile: pickFile,
    exportFile: exportFile,
  ),
);

class _PlannerSettings extends StatefulWidget {
  const _PlannerSettings({
    required this.store,
    required this.messenger,
    required this.eventMode,
    required this.shared,
    required this.pickFile,
    required this.exportFile,
  });
  final PlannerStore store;
  final ScaffoldMessengerState? messenger;
  final bool eventMode, shared;
  final Future<String?> Function() pickFile;
  final Future<bool> Function(String) exportFile;
  @override
  State<_PlannerSettings> createState() => _PlannerSettingsState();
}

class _PlannerSettingsState extends State<_PlannerSettings> {
  late final _name = TextEditingController(text: widget.store.weddingName);
  late DateTime? _date = widget.store.weddingDate;
  String? _status, _nameError;
  final _nameFocus = FocusNode();
  final _statusKey = GlobalKey();
  bool _error = false;
  bool _busy = false;
  @override
  void dispose() {
    _nameFocus.dispose();
    _name.dispose();
    super.dispose();
  }

  void _message(String text, {bool error = false}) {
    if (mounted) {
      setState(() {
        _status = text;
        _error = error;
      });
      if (usePhoneLayout(context)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final status = _statusKey.currentContext;
          if (status != null) {
            Scrollable.ensureVisible(
              status,
              alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
            );
          }
        });
      }
    }
  }

  Future<void> _copy() async {
    try {
      await Clipboard.setData(ClipboardData(text: widget.store.exportJson()));
      _message(
        'Backup copied. Paste it into a text file and keep it somewhere safe.',
      );
    } catch (_) {
      _message(
        'Clipboard unavailable. Open the backup text and copy it manually.',
        error: true,
      );
      if (mounted) await _backupText();
    }
  }

  Future<void> _backupText() => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('Your backup', style: titleStyle(24)),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: SelectableText(widget.store.exportJson()),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Done'),
        ),
      ],
    ),
  );
  Future<void> _export() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _status = null;
    });
    try {
      final name = _name.text.trim();
      if (name != widget.store.weddingName ||
          _date != widget.store.weddingDate) {
        if (name.isEmpty) {
          _message('Enter a name before exporting.', error: true);
          return;
        }
        final saveEdits = await confirmPlannerAction(
          context,
          title: 'Include your settings changes?',
          message: 'Save the name and date shown here so your exported file includes them.',
          confirm: 'Save and export',
          destructive: false,
        );
        if (!saveEdits || !mounted) return;
        widget.store.setWedding(name, _date);
      }
      if (widget.store.saving) await widget.store.saved;
      if (!mounted) return;
      if (await widget.exportFile(widget.store.exportJson(pretty: true))) {
        _message(
          kIsWeb
              ? 'Download started. You can send the downloaded JSON file to your partner.'
              : 'Plan exported. You can send the JSON file to your partner.',
        );
      }
    } catch (_) {
      _message(
        'Couldn’t export the plan. Try another location or use Copy backup.',
        error: true,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restore({required bool fromFile}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _status = null;
    });
    try {
      PlannerStore? imported;
      if (fromFile) {
        final data = await widget.pickFile();
        if (!mounted || data == null) return;
        try {
          imported = PlannerStore()..restore(data, persist: false);
        } catch (_) {
          _message(
            'This file is not a supported Everafter plan. Your current plan is unchanged.',
            error: true,
          );
          return;
        }
      }
      if (!mounted) return;
      final reviewed = await showPlannerEditor<PlannerStore>(
        barrierDismissible: true,
        context: context,
        builder: (_) => _RestoreDialog(filePreview: imported),
      );
      if (!mounted || reviewed == null) return;
      if (widget.shared) {
        final confirmed = await confirmPlannerAction(
          context,
          title: 'Replace this shared event?',
          message: 'This backup will replace the budget, calendar, to-dos, notes and guests for everyone editing this event.',
          confirm: 'Replace for everyone',
        );
        if (!mounted || !confirmed) return;
      }
      if (!await widget.store.replaceWithBackup(reviewed)) {
        _message(
          'Couldn’t save the imported plan on this device. Check the available storage. Your current plan is unchanged.',
          error: true,
        );
        return;
      }
      if (!mounted) return;
      final messenger = widget.messenger;
      final temporary = widget.store.storageError != null;
      Navigator.pop(context);
      if (messenger != null && messenger.mounted) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              temporary
                  ? 'Plan opened for this temporary session. Keep your backup file.'
                  : fromFile
                  ? 'Plan imported.'
                  : 'Backup restored.',
            ),
          ),
        );
      }
    } catch (_) {
      _message(
        'Couldn’t read this backup. Choose an Everafter JSON file or use a copied backup. Your current plan is unchanged.',
        error: true,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _blank() async {
    final confirmed = await confirmPlannerAction(
      context,
      title: 'Start a blank plan?',
      message: 'This will remove your guest list, venue options, costs, notes, events, and to-dos from this device. Copy a backup first if you want to keep them.',
      confirm: 'Start blank plan',
    );
    if (!confirmed || !mounted) return;
    setState(() => _busy = true);
    final cleared = await widget.store.replaceWithBackup(PlannerStore());
    if (!mounted) return;
    if (!cleared) {
      setState(() => _busy = false);
      _message(
        'Couldn’t save a blank plan. Your current plan is unchanged.',
        error: true,
      );
      return;
    }
    Navigator.pop(context);
  }

  void _save() {
    if (_name.text.trim().isEmpty) {
      setState(() => _nameError = 'Enter a name.');
      _nameFocus.requestFocus();
      return;
    }
    widget.store.setWedding(_name.text.trim(), _date);
    Navigator.pop(context);
  }

  Widget _fileActions() => Material(
    color: InkColors.surface,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: const BorderSide(color: InkColors.line),
    ),
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: [
        for (final (label, icon, action) in [
          ('Export plan file', Icons.ios_share_rounded, _export),
          (
            'Import plan file',
            Icons.folder_open_rounded,
            () => _restore(fromFile: true),
          ),
          ('Copy backup', Icons.copy_rounded, _copy),
          (
            'Restore backup',
            Icons.restore_rounded,
            () => _restore(fromFile: false),
          ),
        ]) ...[
          if (label != 'Export plan file') const Divider(height: 1, indent: 54),
          ListTile(
            leading: Icon(icon, color: InkColors.plum, size: 21),
            title: Text(label),
            trailing: const Icon(
              Icons.chevron_right_rounded,
              color: InkColors.muted,
              size: 20,
            ),
            enabled: !_busy,
            onTap: _busy ? null : action,
          ),
        ],
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final phone = usePhoneLayout(context);
    return PlannerEditor(
      title: 'Planner settings',
      titleSize: 28,
      width: 440,
      cancel: 'Close',
      busy: _busy,
      onSubmit: _busy ? null : _save,
      submit: 'Save settings',
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 6),
          PlannerTextField(
            controller: _name,
            maxLength: 70,
            focusNode: _nameFocus,
            onChanged: (_) {
              if (_nameError != null) setState(() => _nameError = null);
            },
            decoration: InputDecoration(
              errorText: _nameError,
              labelText: widget.eventMode ? 'Event name' : 'Wedding name',
              counterText: '',
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.calendar_month_outlined, size: 18),
                  onPressed: () async {
                    final initial = _date ?? DateTime.now();
                    final picked = await showPlannerDatePicker(
                      helpText: widget.eventMode
                          ? 'Event date'
                          : 'Wedding date',
                      context: context,
                      initialDate: initial,
                      firstDate: initial.year < 1900 ? initial : DateTime(1900),
                      lastDate: initial.year > 2200
                          ? initial
                          : DateTime(2200, 12, 31),
                    );
                    if (picked != null && mounted) {
                      setState(() => _date = picked);
                    }
                  },
                  label: Text(
                    _date == null
                        ? widget.eventMode
                              ? 'Set event date'
                              : 'Set wedding date'
                        : DateFormat.yMMMMd().format(_date!),
                  ),
                ),
              ),
              if (_date != null)
                IconButton(
                  onPressed: () => setState(() => _date = null),
                  tooltip: widget.eventMode
                      ? 'Clear event date'
                      : 'Clear wedding date',
                  icon: const Icon(Icons.close_rounded, size: 18),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            widget.eventMode
                ? 'The event date also appears on this event’s calendar.'
                : 'Your wedding date also appears as an all-day calendar event.',
            style: const TextStyle(fontSize: 12, color: InkColors.muted),
          ),
          const Divider(height: 32),
          Text(
            widget.eventMode ? 'Event backup' : 'Back up and share',
            style: titleStyle(21),
          ),
          const SizedBox(height: 6),
          Text(
            widget.eventMode
                ? 'A backup includes only this event, without access keys or live updates. Use Share event to edit together.'
                : phone
                ? 'A plan file includes all your details and photos. Share it privately. Each copy is edited separately.'
                : 'Export your saved plan as a JSON file to keep a backup or send to your partner. It includes your guests, costs, photos, notes, calendar, and to-dos. Share it privately. Each copy is edited separately.',
            style: const TextStyle(color: InkColors.muted, fontSize: 13),
          ),
          const SizedBox(height: 12),
          if (phone)
            _fileActions()
          else ...[
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                FilledButton.icon(
                  onPressed: _busy ? null : _export,
                  icon: const Icon(Icons.file_download_outlined, size: 18),
                  label: const Text('Export plan file'),
                ),
                OutlinedButton.icon(
                  onPressed: _busy ? null : () => _restore(fromFile: true),
                  icon: const Icon(Icons.file_upload_outlined, size: 18),
                  label: const Text('Import plan file'),
                ),
              ],
            ),
            Wrap(
              spacing: 8,
              children: [
                TextButton.icon(
                  onPressed: _busy ? null : _copy,
                  icon: const Icon(Icons.copy_rounded, size: 16),
                  label: const Text('Copy backup'),
                ),
                TextButton.icon(
                  onPressed: _busy ? null : () => _restore(fromFile: false),
                  icon: const Icon(Icons.restore_rounded, size: 17),
                  label: const Text('Restore backup'),
                ),
              ],
            ),
          ],
          if (_busy && phone) const LinearProgressIndicator(),
          if (_status != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Semantics(
                key: _statusKey,
                liveRegion: true,
                child: Text(
                  _status!,
                  style: TextStyle(
                    color: _error ? InkColors.rose : InkColors.sage,
                    fontSize: 13,
                  ),
                ),
              ),
            ),
          if (!widget.shared) ...[
            const Divider(height: 30),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _busy ? null : _blank,
                style: TextButton.styleFrom(
                  foregroundColor: Theme.of(context).colorScheme.error,
                ),
                icon: const Icon(Icons.note_add_outlined, size: 17),
                label: const Text('Start a blank plan'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _RestoreDialog extends StatefulWidget {
  const _RestoreDialog({this.filePreview});
  final PlannerStore? filePreview;
  @override
  State<_RestoreDialog> createState() => _RestoreDialogState();
}

class _RestoreDialogState extends State<_RestoreDialog> {
  final _text = TextEditingController();
  String? _error;
  late PlannerStore? _preview = widget.filePreview;
  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _verify() {
    try {
      final plan = PlannerStore()..restore(_text.text, persist: false);
      FocusScope.of(context).unfocus();
      setState(() {
        _preview = plan;
        _error = null;
      });
    } catch (_) {
      setState(
        () => _error = 'This is not a valid Everafter backup. Your current plan is unchanged.',
      );
    }
  }

  @override
  Widget build(BuildContext context) => PlannerEditor(
    title: widget.filePreview == null
        ? 'Restore a backup'
        : 'Import plan file?',
    titleSize: 25,
    width: 420,
    submit: _preview == null ? 'Review backup' : 'Replace plan',
    onSubmit: _preview == null
        ? _verify
        : () => Navigator.pop(context, _preview),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.filePreview == null &&
            (_preview == null || !usePhoneLayout(context))) ...[
          const Text(
            'Paste the backup text below. You can review its contents before replacing this plan.',
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _text,
            minLines: 3,
            maxLines: 5,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: 'Backup text',
              errorText: _error,
              errorMaxLines: 3,
            ),
            onChanged: (_) => setState(() {
              _preview = null;
              _error = null;
            }),
          ),
        ],
        if (_preview case final p?)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Text(
              'Replace the current plan with “${p.weddingName}”? The backup has ${p.options.length} venue options, ${p.events.length} events, ${p.tasks.length} to-dos, and ${p.notes.length} notes. Its guest list includes ${p.totalGuestCount} people.\n\nThis replaces all entries in the selected event. To keep both copies, cancel and export your current plan first.',
            ),
          ),
        if (widget.filePreview == null &&
            _preview != null &&
            usePhoneLayout(context))
          TextButton(
            onPressed: () => setState(() => _preview = null),
            child: const Text('Edit backup text'),
          ),
      ],
    ),
  );
}
