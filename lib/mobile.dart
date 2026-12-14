import 'package:cupertino_ui/cupertino_ui.dart' as ios;
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'design.dart';

bool isAppleMobile(BuildContext context) =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

// Keep the phone layout on rotation, including large phones with display cutouts.
bool usePhoneLayout(BuildContext context) {
  if (kIsWeb ||
      (defaultTargetPlatform != TargetPlatform.iOS &&
          defaultTargetPlatform != TargetPlatform.android)) {
    return false;
  }
  final size = MediaQuery.sizeOf(context);
  return size.shortestSide < 600 ||
      size.width - MediaQuery.viewPaddingOf(context).horizontal < 820;
}

class MobilePageHeading extends StatelessWidget {
  const MobilePageHeading({
    super.key,
    required this.title,
    required this.action,
    required this.onPressed,
    this.secondary,
  });

  final String title, action;
  final VoidCallback onPressed;
  final Widget? secondary;

  @override
  Widget build(BuildContext context) {
    final apple = isAppleMobile(context);
    final heading = Semantics(
      header: true,
      child: Text(title, style: titleStyle(33)),
    );
    final button = apple
        ? ios.CupertinoButton(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            onPressed: onPressed,
            foregroundColor: InkColors.plum,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(ios.CupertinoIcons.plus_circle_fill, size: 22),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    action,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          )
        : FilledButton.icon(
            onPressed: onPressed,
            style: FilledButton.styleFrom(
              shape: const StadiumBorder(),
              padding: const EdgeInsets.symmetric(horizontal: 16),
            ),
            icon: const Icon(Icons.add, size: 20),
            label: Text(action),
          );
    return LayoutBuilder(
      builder: (context, box) {
        final stacked =
            MediaQuery.textScalerOf(context).scale(16) > 21 ||
            (secondary != null && box.maxWidth < 290);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (stacked) heading,
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (!stacked)
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: heading,
                    ),
                  ),
                ?secondary,
                const SizedBox(width: 6),
                if (stacked) Flexible(child: button) else button,
              ],
            ),
          ],
        );
      },
    );
  }
}

class MobileSegments<T extends Object> extends StatelessWidget {
  const MobileSegments({
    super.key,
    required this.items,
    required this.value,
    required this.onChanged,
  });
  final Map<T, String> items;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    Widget label(String text) => Text(
      text,
      textAlign: TextAlign.center,
      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
    );
    if (isAppleMobile(context)) {
      return SizedBox(
        width: double.infinity,
        child: ios.CupertinoSlidingSegmentedControl<T>(
          groupValue: value,
          backgroundColor: const Color(0xffede8e6),
          thumbColor: InkColors.surface,
          children: {
            for (final item in items.entries)
              item.key: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Center(child: label(item.value)),
              ),
          },
          onValueChanged: (choice) {
            if (choice != null && choice != value) onChanged(choice);
          },
        ),
      );
    }
    return SegmentedButton<T>(
      expandedInsets: EdgeInsets.zero,
      showSelectedIcon: false,
      style: SegmentedButton.styleFrom(
        selectedBackgroundColor: InkColors.pale,
        selectedForegroundColor: InkColors.plum,
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        side: const BorderSide(color: Color(0xffc8b9bf)),
      ),
      segments: [
        for (final item in items.entries)
          ButtonSegment<T>(value: item.key, label: label(item.value)),
      ],
      selected: {value},
      onSelectionChanged: (selection) => onChanged(selection.single),
    );
  }
}

class MobileSearchField extends StatelessWidget {
  const MobileSearchField({
    super.key,
    required this.controller,
    required this.hint,
    required this.onChanged,
    required this.onClear,
    this.autofocus = false,
  });
  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    if (isAppleMobile(context)) {
      return ios.CupertinoSearchTextField(
        controller: controller,
        autofocus: autofocus,
        autocorrect: false,
        placeholder: hint,
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
        onChanged: onChanged,
        onSuffixTap: onClear,
      );
    }
    return ValueListenableBuilder(
      valueListenable: controller,
      builder: (context, value, _) => TextField(
        controller: controller,
        autofocus: autofocus,
        autocorrect: false,
        enableSuggestions: false,
        textInputAction: TextInputAction.search,
        onChanged: onChanged,
        decoration: InputDecoration(
          hintText: hint,
          prefixIcon: const Icon(Icons.search_rounded),
          suffixIcon: value.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Clear search',
                  onPressed: onClear,
                  icon: const Icon(Icons.close_rounded),
                ),
          filled: true,
          fillColor: const Color(0xfff0ebe9),
          enabledBorder: const OutlineInputBorder(
            borderRadius: BorderRadius.all(Radius.circular(32)),
            borderSide: BorderSide.none,
          ),
          focusedBorder: const OutlineInputBorder(
            borderRadius: BorderRadius.all(Radius.circular(32)),
            borderSide: BorderSide(color: InkColors.plum),
          ),
        ),
      ),
    );
  }
}

Future<T?> showPlannerEditor<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = false,
}) {
  if (!usePhoneLayout(context)) {
    return showDialog<T>(
      context: context,
      barrierDismissible: barrierDismissible,
      builder: builder,
    );
  }
  FocusScope.of(context).unfocus();
  return Navigator.of(context).push<T>(
    isAppleMobile(context)
        ? ios.CupertinoPageRoute<T>(builder: builder, fullscreenDialog: true)
        : MaterialPageRoute<T>(builder: builder, fullscreenDialog: true),
  );
}

class PlannerEditor extends StatelessWidget {
  const PlannerEditor({
    super.key,
    required this.title,
    required this.content,
    required this.submit,
    required this.onSubmit,
    this.destructive,
    this.width = 480,
    this.titleSize = 27,
    this.cancel = 'Cancel',
    this.busy = false,
  });
  final String title, submit, cancel;
  final Widget content;
  final Widget? destructive;
  final VoidCallback? onSubmit;
  final double width, titleSize;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    void close() => Navigator.of(context).pop();
    if (!usePhoneLayout(context)) {
      return AlertDialog(
        scrollable: true,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        title: Text(title, style: titleStyle(titleSize)),
        content: SizedBox(width: width, child: content),
        actions: [
          ?destructive,
          TextButton(onPressed: busy ? null : close, child: Text(cancel)),
          FilledButton(onPressed: onSubmit, child: Text(submit)),
        ],
      );
    }
    final available =
        MediaQuery.sizeOf(context).width -
        MediaQuery.paddingOf(context).horizontal;
    final stacked =
        available < 365 ||
        MediaQuery.textScalerOf(context).scale(17) > 20 ||
        title.length > 14 ||
        title.length + submit.length > 22;
    return PopScope(
      canPop: !busy,
      child: Scaffold(
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Material(
                color: InkColors.surface,
                child: _EditorToolbar(
                  title: stacked ? null : title,
                  cancel: cancel,
                  onCancel: busy ? null : close,
                  submit: submit,
                  onSubmit: onSubmit,
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: () => FocusScope.of(context).unfocus(),
                  excludeFromSemantics: true,
                  child: SingleChildScrollView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.fromLTRB(20, 22, 20, 32),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 580),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (stacked)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 20),
                                child: Semantics(
                                  header: true,
                                  namesRoute: true,
                                  child: Text(
                                    title,
                                    style: titleStyle(titleSize),
                                  ),
                                ),
                              ),
                            content,
                            if (destructive != null) ...[
                              const Divider(height: 36),
                              destructive!,
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The navigation bar and picker share the same action order and touch targets.
class _EditorToolbar extends StatelessWidget {
  const _EditorToolbar({
    required this.title,
    required this.cancel,
    required this.onCancel,
    required this.submit,
    required this.onSubmit,
  });

  final String? title;
  final String cancel, submit;
  final VoidCallback? onCancel, onSubmit;

  @override
  Widget build(BuildContext context) {
    final apple = isAppleMobile(context);
    final action = FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        submit,
        style: TextStyle(
          fontSize: apple ? 17 : 16,
          fontWeight: apple ? FontWeight.w600 : FontWeight.w700,
        ),
      ),
    );
    const insets = EdgeInsets.symmetric(horizontal: 8);
    return Padding(
      padding: insets,
      child: SizedBox(
        height: 56,
        child: LayoutBuilder(
          builder: (context, box) => NavigationToolbar(
            centerMiddle: apple,
            middleSpacing: 8,
            leading: apple
                ? ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: box.maxWidth * .38),
                    child: ios.CupertinoButton(
                      padding: insets,
                      foregroundColor: InkColors.plum,
                      onPressed: onCancel,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(cancel),
                      ),
                    ),
                  )
                : IconButton(
                    tooltip: cancel,
                    onPressed: onCancel,
                    icon: const Icon(Icons.close),
                  ),
            middle: title == null
                ? null
                : Semantics(
                    header: true,
                    namesRoute: true,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        title!,
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: apple ? 17 : 20,
                        ),
                      ),
                    ),
                  ),
            trailing: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: box.maxWidth * (title == null ? .62 : .40),
              ),
              child: apple
                  ? ios.CupertinoButton(
                      padding: insets,
                      foregroundColor: InkColors.plum,
                      onPressed: onSubmit,
                      child: action,
                    )
                  : TextButton(onPressed: onSubmit, child: action),
            ),
          ),
        ),
      ),
    );
  }
}

Future<bool> confirmPlannerAction(
  BuildContext context, {
  required String title,
  required String message,
  required String confirm,
  String cancel = 'Cancel',
  bool destructive = true,
}) async {
  final result = isAppleMobile(context)
      ? await ios.showCupertinoDialog<bool>(
          context: context,
          builder: (context) => ios.CupertinoAlertDialog(
            title: Text(title),
            content: Text(message),
            actions: [
              ios.CupertinoDialogAction(
                onPressed: () => Navigator.pop(context, false),
                isDefaultAction: destructive,
                child: Text(cancel),
              ),
              ios.CupertinoDialogAction(
                onPressed: () => Navigator.pop(context, true),
                isDestructiveAction: destructive,
                isDefaultAction: !destructive,
                child: Text(confirm),
              ),
            ],
          ),
        )
      : await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(title),
            content: Text(message),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(cancel),
              ),
              FilledButton(
                style: destructive
                    ? FilledButton.styleFrom(
                        backgroundColor: Theme.of(context).colorScheme.error,
                      )
                    : null,
                onPressed: () => Navigator.pop(context, true),
                child: Text(confirm),
              ),
            ],
          ),
        );
  return result ?? false;
}

Future<DateTime?> showPlannerDatePicker({
  required BuildContext context,
  required DateTime initialDate,
  required DateTime firstDate,
  required DateTime lastDate,
  String? helpText,
}) {
  if (!isAppleMobile(context)) {
    return showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: firstDate,
      lastDate: lastDate,
      helpText: helpText,
    );
  }
  return _applePicker(
    context,
    initial: DateUtils.dateOnly(initialDate),
    first: DateUtils.dateOnly(firstDate),
    last: DateUtils.dateOnly(lastDate),
    title: helpText ?? 'Choose date',
  );
}

Future<TimeOfDay?> showPlannerTimePicker({
  required BuildContext context,
  required TimeOfDay initialTime,
  String? helpText,
}) async {
  if (!isAppleMobile(context)) {
    return showTimePicker(
      context: context,
      initialTime: initialTime,
      helpText: helpText,
    );
  }
  final picked = await _applePicker(
    context,
    initial: DateTime(2000, 1, 1, initialTime.hour, initialTime.minute),
    title: helpText ?? 'Choose time',
  );
  return picked == null ? null : TimeOfDay.fromDateTime(picked);
}

Future<DateTime?> _applePicker(
  BuildContext context, {
  required DateTime initial,
  required String title,
  DateTime? first,
  DateTime? last,
}) {
  FocusScope.of(context).unfocus();
  var value = initial;
  return ios.showCupertinoModalPopup<DateTime>(
    context: context,
    semanticsDismissible: true,
    builder: (context) => Material(
      color: InkColors.surface,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _EditorToolbar(
              title: title,
              cancel: 'Cancel',
              onCancel: () => Navigator.pop(context),
              submit: 'Done',
              onSubmit: () => Navigator.pop(context, value),
            ),
            Flexible(
              child: SizedBox(
                height: 220,
                child: ios.CupertinoDatePicker(
                  mode: first == null
                      ? ios.CupertinoDatePickerMode.time
                      : ios.CupertinoDatePickerMode.date,
                  initialDateTime: initial,
                  minimumDate: first,
                  maximumDate: last,
                  minimumYear: first?.year ?? 1,
                  maximumYear: last?.year,
                  use24hFormat: MediaQuery.alwaysUse24HourFormatOf(context),
                  onDateTimeChanged: (date) => value = date,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
