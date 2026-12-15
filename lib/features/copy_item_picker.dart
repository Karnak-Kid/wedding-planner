part of 'budget_page.dart';

Future<BudgetOption?> _pickCopyDestination(
  BuildContext context,
  PlannerStore store,
  String sourceId,
  String itemId,
) {
  final apple = usePhoneLayout(context) && isAppleMobile(context);

  Widget picker(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      // A partner can change the price, guest counts or available options
      // while this picker is open.
      final options = store.options;
      final source = options.where((o) => o.id == sourceId).firstOrNull;
      final item = source?.items.where((i) => i.id == itemId).firstOrNull;
      final title = item == null
          ? 'This item is no longer available.'
          : options.length == 1
          ? 'No other options are available.'
          : 'Copy “${item.name}” to…';
      final choices = <Widget>[];
      if (item != null) {
        for (final option in options) {
          if (option.id == sourceId) continue;
          final price = store.money(item.totalFor(option.guests));
          final label = Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: apple
                ? CrossAxisAlignment.center
                : CrossAxisAlignment.start,
            children: [
              Text(
                option.name,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 3),
              Text(
                '${_guestCount(option.guests)} · +$price',
                style: const TextStyle(fontSize: 14, color: InkColors.muted),
              ),
            ],
          );
          void choose() => Navigator.pop(context, option);
          choices.add(
            apple
                ? cupertino.CupertinoActionSheetAction(
                    key: ValueKey(('copy-to', option.id)),
                    onPressed: choose,
                    child: label,
                  )
                : SimpleDialogOption(
                    key: ValueKey(('copy-to', option.id)),
                    onPressed: choose,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 12,
                    ),
                    child: label,
                  ),
          );
        }
      }
      void cancel() => Navigator.pop(context);
      if (apple) {
        return cupertino.CupertinoActionSheet(
          title: Text(title),
          actions: choices,
          cancelButton: cupertino.CupertinoActionSheetAction(
            onPressed: cancel,
            child: const Text('Cancel'),
          ),
        );
      }
      return AlertDialog(
        scrollable: true,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        title: Text(title, style: titleStyle(24)),
        contentPadding: const EdgeInsets.only(top: 12),
        content: SizedBox(
          width: 380,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: choices,
          ),
        ),
        actions: [TextButton(onPressed: cancel, child: const Text('Cancel'))],
      );
    },
  );

  return apple
      ? cupertino.showCupertinoModalPopup<BudgetOption>(
          context: context,
          builder: picker,
        )
      : showDialog<BudgetOption>(context: context, builder: picker);
}
