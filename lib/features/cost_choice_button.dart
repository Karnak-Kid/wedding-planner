part of 'budget_page.dart';

/// The quick picker changes one quote without opening the quote editor.
class _CostChoiceButton extends StatelessWidget {
  const _CostChoiceButton({
    required this.item,
    required this.store,
    required this.guests,
    required this.compact,
    required this.onManage,
    required this.onChoose,
  });
  final CostItem item;
  final PlannerStore store;
  final int guests;
  final bool compact;
  final VoidCallback onManage;
  final ValueChanged<String> onChoose;

  @override
  Widget build(BuildContext context) {
    final active = item.selectedChoice;
    final phone = usePhoneLayout(context);
    final height = phone
        ? 48.0
        : compact
        ? 44.0
        : 33.0;
    if (active == null) {
      final label = 'Compare quotes for ${item.name}';
      return Tooltip(
        message: label,
        excludeFromSemantics: true,
        child: TextButton.icon(
          onPressed: onManage,
          icon: const Icon(Icons.compare_arrows_rounded, size: 16),
          label: Text(
            'Compare quotes',
            semanticsLabel: label,
            style: TextStyle(
              fontSize: phone ? 13 : 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          style: TextButton.styleFrom(
            alignment: Alignment.centerLeft,
            foregroundColor: InkColors.plum,
            minimumSize: Size(0, height),
            padding: const EdgeInsets.symmetric(horizontal: 3),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
        ),
      );
    }
    return PopupMenuButton<({String? id})>(
      tooltip: 'Choose quote for ${item.name}',
      onSelected: (action) {
        final id = action.id;
        if (id == null) {
          onManage();
        } else {
          onChoose(id);
        }
      },
      constraints: const BoxConstraints(minWidth: 215, maxWidth: 318),
      itemBuilder: (_) => [
        for (final choice in item.choices)
          PopupMenuItem(
            value: (id: choice.id),
            child: Semantics(
              selected: active.id == choice.id,
              child: Row(
                children: [
                  SizedBox(
                    width: 20,
                    child: active.id == choice.id
                        ? const Icon(
                            Icons.check_rounded,
                            color: InkColors.plum,
                            size: 17,
                          )
                        : null,
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            choice.name,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          Text(
                            '${store.money(choice.totalFor(guests))} total · ${choice.perGuest ? 'Per guest' : 'Fixed cost'}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: InkColors.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        const PopupMenuDivider(),
        const PopupMenuItem(
          value: (id: null),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.tune_rounded, size: 17),
              SizedBox(width: 10),
              Flexible(child: Text('Manage quotes')),
            ],
          ),
        ),
      ],
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: height),
        child: Align(
          widthFactor: 1,
          alignment: Alignment.centerLeft,
          child: Container(
            padding: const EdgeInsets.fromLTRB(7, 3, 4, 3),
            decoration: BoxDecoration(
              color: InkColors.pale,
              borderRadius: BorderRadius.circular(7),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.check_rounded,
                  color: InkColors.plum,
                  size: 13,
                ),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    active.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: phone ? 13 : 12,
                      fontWeight: FontWeight.w600,
                      color: InkColors.plum,
                    ),
                  ),
                ),
                const Icon(
                  Icons.arrow_drop_down,
                  color: InkColors.plum,
                  size: 18,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
