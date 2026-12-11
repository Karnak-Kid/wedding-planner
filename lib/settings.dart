import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import 'design.dart';
import 'plan_files.dart';
import 'planner.dart';

Future<void> showPlannerSettings(
  BuildContext context,
  PlannerStore store, {
  Future<String?> Function() pickFile = pickPlanFile,
  Future<bool> Function(String) exportFile = exportPlanFile,
}) => showDialog<void>(
  context: context,
  builder: (_) => _PlannerSettings(
    store: store,
    pickFile: pickFile,
    exportFile: exportFile,
  ),
);

class _PlannerSettings extends StatefulWidget {
  const _PlannerSettings({
    required this.store,
    required this.pickFile,
    required this.exportFile,
  });
  final PlannerStore store;
  final Future<String?> Function() pickFile;
  final Future<bool> Function(String) exportFile;
  @override
  State<_PlannerSettings> createState() => _PlannerSettingsState();
}

class _PlannerSettingsState extends State<_PlannerSettings> {
  late final _name = TextEditingController(text: widget.store.weddingName);
  late DateTime? _date = widget.store.weddingDate;
  String? _status;
  bool _error = false;
  bool _busy = false;
  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _message(String text, {bool error = false}) {
    if (mounted) {
      setState(() {
        _status = text;
        _error = error;
      });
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
          _message('Enter a wedding name before exporting.', error: true);
          return;
        }
        final saveEdits = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Include your settings changes?'),
            content: const Text(
              'Save the wedding name and date shown here so your exported file includes them.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Save and export'),
              ),
            ],
          ),
        );
        if (saveEdits != true || !mounted) return;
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
      final reviewed = await showDialog<PlannerStore>(
        context: context,
        builder: (_) => _RestoreDialog(filePreview: imported),
      );
      if (!mounted || reviewed == null) return;
      if (!await widget.store.replaceWithBackup(reviewed)) {
        _message(
          'Couldn’t save the imported plan on this device. Check the available storage. Your current plan is unchanged.',
          error: true,
        );
        return;
      }
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      final temporary = widget.store.storageError != null;
      Navigator.pop(context);
      messenger?.showSnackBar(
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
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Start a blank plan?', style: titleStyle(25)),
        content: const Text(
          'This will remove your guest list, venue options, costs, notes, events, and to-dos from this device. Copy a backup first if you want to keep them.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Start blank plan'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    widget.store.restore(PlannerStore().exportJson());
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
    title: Text('Planner settings', style: titleStyle(28)),
    content: SizedBox(
      width: 440,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 6),
          PlannerTextField(
            controller: _name,
            maxLength: 70,
            decoration: const InputDecoration(
              labelText: 'Wedding name',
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
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: _date ?? DateTime.now(),
                      firstDate: DateTime(1900),
                      lastDate: DateTime(2200),
                    );
                    if (picked != null && mounted) {
                      setState(() => _date = picked);
                    }
                  },
                  label: Text(
                    _date == null
                        ? 'Set wedding date'
                        : DateFormat.yMMMMd().format(_date!),
                  ),
                ),
              ),
              if (_date != null)
                IconButton(
                  onPressed: () => setState(() => _date = null),
                  tooltip: 'Clear wedding date',
                  icon: const Icon(Icons.close_rounded, size: 18),
                ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'Your wedding date also appears as an all-day calendar event.',
            style: TextStyle(fontSize: 12, color: InkColors.muted),
          ),
          const Divider(height: 32),
          Text('Back up and share', style: titleStyle(21)),
          const SizedBox(height: 6),
          const Text(
            'Export your saved plan as a JSON file to keep a backup or send to your partner. It includes your guests, costs, photos, notes, calendar, and to-dos. Share it privately. Each copy is edited separately.',
            style: TextStyle(color: InkColors.muted, fontSize: 13),
          ),
          const SizedBox(height: 12),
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
          if (_status != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                _status!,
                style: TextStyle(
                  color: _error ? InkColors.rose : InkColors.sage,
                  fontSize: 13,
                ),
              ),
            ),
          const Divider(height: 30),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _busy ? null : _blank,
              icon: const Icon(Icons.note_add_outlined, size: 17),
              label: const Text('Start a blank plan'),
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: _busy ? null : () => Navigator.pop(context),
        child: const Text('Close'),
      ),
      FilledButton(
        onPressed: _busy
            ? null
            : () {
                if (_name.text.trim().isEmpty) {
                  _message('Enter a wedding name.', error: true);
                  return;
                }
                widget.store.setWedding(_name.text.trim(), _date);
                Navigator.pop(context);
              },
        child: const Text('Save settings'),
      ),
    ],
  );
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
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
    title: Text(
      widget.filePreview == null ? 'Restore a backup' : 'Import plan file?',
      style: titleStyle(25),
    ),
    content: SizedBox(
      width: 420,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.filePreview == null) ...[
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
                'Replace the current plan with “${p.weddingName}”? The backup has ${p.options.length} venue options, ${p.events.length} events, ${p.tasks.length} to-dos, and ${p.notes.length} notes. Its guest list includes ${p.totalGuestCount} people.\n\nThis replaces all entries on this device. To keep both copies, cancel and export your current plan first.',
              ),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _preview == null
            ? _verify
            : () => Navigator.pop(context, _preview),
        child: Text(_preview == null ? 'Review backup' : 'Replace plan'),
      ),
    ],
  );
}
