import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import 'design.dart';
import 'features/budget_page.dart';
import 'features/calendar_page.dart';
import 'features/guests_page.dart';
import 'features/organizer_pages.dart';
import 'planner.dart';
import 'settings.dart';
import 'storage.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    for (final (label, path) in [
      ('Fraunces', 'assets/fonts/Fraunces-OFL.txt'),
      ('DM Sans', 'assets/fonts/DMSans-OFL.txt'),
      ('SymSpell frequency dictionary', 'assets/spelling/LICENSE.txt'),
    ]) {
      yield LicenseEntryWithLineBreaks([
        label,
      ], await rootBundle.loadString(path));
    }
  });
  runApp(const EverafterBootstrap());
}

class EverafterBootstrap extends StatefulWidget {
  const EverafterBootstrap({super.key});
  @override
  State<EverafterBootstrap> createState() => _EverafterBootstrapState();
}

class _EverafterBootstrapState extends State<EverafterBootstrap> {
  late Future<PlannerStore> _plan;
  Future<PlannerStore> _load() async {
    final data = await loadPlan();
    if (data == null) {
      final store = PlannerStore.sample(writer: writePlan);
      store.retrySave();
      await store.saved;
      return store;
    }
    return PlannerStore(writer: writePlan)..restore(data, persist: false);
  }

  @override
  void initState() {
    super.initState();
    _plan = _load();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<PlannerStore>(
    future: _plan,
    builder: (context, snapshot) {
      if (snapshot.hasData) return EverafterApp(store: snapshot.requireData);
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: plannerTheme(),
        home: Scaffold(
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const FlowerMark(size: 50),
                  const SizedBox(height: 16),
                  Text('Everafter', style: titleStyle(38)),
                  const SizedBox(height: 14),
                  if (snapshot.hasError) ...[
                    const Text(
                      'Your saved plan could not be opened. The original data has been preserved.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () => setState(() => _plan = _load()),
                      child: const Text('Try again'),
                    ),
                    TextButton(
                      onPressed: () => setState(
                        () => _plan = Future.value(
                          PlannerStore.sample()..storageError = 'Temporary session. Copy a backup to keep your changes.',
                        ),
                      ),
                      child: const Text('Open a temporary planner'),
                    ),
                  ] else
                    const CircularProgressIndicator(strokeWidth: 2),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

class EverafterApp extends StatelessWidget {
  const EverafterApp({super.key, required this.store});
  final PlannerStore store;
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'Everafter · Wedding planner',
    theme: plannerTheme(),
    home: PlannerShell(store: store),
  );
}

enum PlannerTab {
  budget(
    'Budget',
    Icons.account_balance_wallet_outlined,
    Icons.account_balance_wallet_rounded,
  ),
  calendar(
    'Calendar',
    Icons.calendar_month_outlined,
    Icons.calendar_month_rounded,
  ),
  tasks('To-dos', Icons.checklist_rounded, Icons.checklist_rounded),
  notes('Notes', Icons.edit_note_rounded, Icons.edit_note_rounded),
  guests('Guests', Icons.people_outline_rounded, Icons.people_rounded);

  const PlannerTab(this.label, this.icon, this.activeIcon);
  final String label;
  final IconData icon, activeIcon;
}

class PlannerShell extends StatefulWidget {
  const PlannerShell({super.key, required this.store});
  final PlannerStore store;
  @override
  State<PlannerShell> createState() => _PlannerShellState();
}

class _PlannerShellState extends State<PlannerShell> {
  var _tab = PlannerTab.budget;
  void _settings() => showPlannerSettings(context, widget.store);
  void _go(PlannerTab value) {
    if (_tab != value) setState(() => _tab = value);
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    return LayoutBuilder(
      builder: (context, box) {
        // A landscape phone can be wide but too short for the sidebar.
        final insets = MediaQuery.paddingOf(context);
        final desktop =
            box.maxWidth - insets.horizontal >= 820 &&
            box.maxHeight - insets.vertical >= 480;
        return Scaffold(
          bottomNavigationBar: desktop
              ? null
              : NavigationBar(
                  backgroundColor: InkColors.surface,
                  surfaceTintColor: Colors.transparent,
                  indicatorColor: InkColors.pale,
                  height: 68,
                  selectedIndex: _tab.index,
                  onDestinationSelected: (i) => _go(PlannerTab.values[i]),
                  destinations: [
                    for (final item in PlannerTab.values)
                      NavigationDestination(
                        icon: Icon(item.icon),
                        selectedIcon: Icon(
                          item.activeIcon,
                          color: InkColors.plum,
                        ),
                        label: item.label,
                      ),
                  ],
                ),
          body: SafeArea(
            child: Row(
              children: [
                if (desktop)
                  _Sidebar(
                    store: store,
                    tab: _tab,
                    onTab: _go,
                    onSettings: _settings,
                  ),
                Expanded(
                  child: Column(
                    children: [
                      Container(
                        height: 58,
                        padding: EdgeInsets.symmetric(
                          horizontal: desktop ? 36 : 18,
                        ),
                        decoration: const BoxDecoration(
                          color: InkColors.surface,
                          border: Border(
                            bottom: BorderSide(color: InkColors.line),
                          ),
                        ),
                        child: Row(
                          children: [
                            if (desktop) ...[
                              const Icon(
                                Icons.grid_view_outlined,
                                size: 15,
                                color: InkColors.muted,
                              ),
                              const SizedBox(width: 9),
                              const Text(
                                'Workspace',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: InkColors.muted,
                                ),
                              ),
                              const Padding(
                                padding: EdgeInsets.symmetric(horizontal: 9),
                                child: Icon(
                                  Icons.chevron_right_rounded,
                                  size: 16,
                                  color: InkColors.muted,
                                ),
                              ),
                              Text(
                                _tab.label,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ] else ...[
                              const FlowerMark(size: 30),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      'Everafter',
                                      style: titleStyle(25),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                            if (desktop) const Spacer(),
                            ListenableBuilder(
                              listenable: store,
                              builder: (_, _) => Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    store.storageError == null
                                        ? Icons.circle
                                        : Icons.warning_amber_rounded,
                                    size: store.storageError == null ? 6 : 16,
                                    color: store.storageError == null
                                        ? InkColors.sage
                                        : InkColors.rose,
                                  ),
                                  const SizedBox(width: 7),
                                  Text(
                                    store.storageError != null
                                        ? 'Unsaved'
                                        : store.saving
                                        ? 'Saving…'
                                        : desktop
                                        ? 'Saved on this device'
                                        : 'Local plan',
                                    style: const TextStyle(
                                      color: InkColors.muted,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (!desktop)
                              IconButton(
                                onPressed: _settings,
                                tooltip: 'Planner settings',
                                icon: const Icon(Icons.tune_rounded, size: 20),
                              ),
                          ],
                        ),
                      ),
                      ListenableBuilder(
                        listenable: store,
                        builder: (_, _) => store.storageError == null
                            ? const SizedBox.shrink()
                            : ColoredBox(
                                color: InkColors.pale,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Text(store.storageError!),
                                      ),
                                      TextButton(
                                        onPressed: _settings,
                                        child: const Text('Settings'),
                                      ),
                                      TextButton(
                                        onPressed: store.retrySave,
                                        child: const Text('Retry'),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                      ),
                      Expanded(
                        child: IndexedStack(
                          index: _tab.index,
                          children: [
                            BudgetPage(store: store),
                            CalendarPage(store: store),
                            TasksPage(store: store),
                            NotesPage(store: store),
                            GuestsPage(store: store),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({
    required this.store,
    required this.tab,
    required this.onTab,
    required this.onSettings,
  });
  final PlannerStore store;
  final PlannerTab tab;
  final ValueChanged<PlannerTab> onTab;
  final VoidCallback onSettings;
  @override
  Widget build(BuildContext context) => Container(
    width: 214,
    decoration: const BoxDecoration(
      color: Color(0xfff6f2f0),
      border: Border(right: BorderSide(color: InkColors.line)),
    ),
    child: Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 29, 16, 12),
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 5),
                child: Row(
                  children: [
                    const FlowerMark(size: 40),
                    const SizedBox(width: 9),
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Everafter',
                              style: titleStyle(
                                31,
                              ).copyWith(color: InkColors.plum, height: 1.04),
                            ),
                            const SizedBox(height: 3),
                            const Text(
                              'WEDDING PLANNER',
                              style: TextStyle(
                                color: InkColors.muted,
                                fontSize: 8.5,
                                letterSpacing: 1.7,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 48),
              const Padding(
                padding: EdgeInsets.only(left: 12, bottom: 12),
                child: Text(
                  'WORKSPACE',
                  style: TextStyle(
                    fontSize: 10,
                    letterSpacing: 1.7,
                    fontWeight: FontWeight.w700,
                    color: InkColors.muted,
                  ),
                ),
              ),
              for (final item in PlannerTab.values)
                Padding(
                  padding: const EdgeInsets.only(bottom: 5),
                  child: Semantics(
                    selected: item == tab,
                    button: true,
                    child: Material(
                      color: item == tab
                          ? const Color(0xffeadddf)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(9),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(9),
                        onTap: () => onTab(item),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                item == tab ? item.activeIcon : item.icon,
                                color: item == tab
                                    ? InkColors.plum
                                    : InkColors.muted,
                                size: 20,
                              ),
                              const SizedBox(width: 13),
                              Text(
                                item.label,
                                style: TextStyle(
                                  fontSize: 14,
                                  color: item == tab
                                      ? InkColors.plum
                                      : InkColors.muted,
                                  fontWeight: item == tab
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                ),
                              ),
                              if (item == tab) ...[
                                const Spacer(),
                                Container(
                                  height: 6,
                                  width: 6,
                                  decoration: const BoxDecoration(
                                    color: InkColors.rose,
                                    shape: BoxShape.circle,
                                  ),
                                ),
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
        if (MediaQuery.sizeOf(context).height > 500)
          ListenableBuilder(
            listenable: store,
            builder: (_, _) => Padding(
              padding: const EdgeInsets.fromLTRB(17, 8, 17, 17),
              child: Material(
                color: const Color(0xffefe8e3),
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  onTap: onSettings,
                  borderRadius: BorderRadius.circular(12),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 16, 12, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.favorite_border_rounded,
                              color: InkColors.plum,
                              size: 16,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                store.weddingName,
                                overflow: TextOverflow.ellipsis,
                                style: titleStyle(17),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                store.weddingDate == null
                                    ? 'Set your wedding date'
                                    : DateFormat.yMMMd().format(
                                        store.weddingDate!,
                                      ),
                                style: const TextStyle(
                                  color: InkColors.muted,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                            const Icon(
                              Icons.arrow_forward_rounded,
                              color: InkColors.muted,
                              size: 14,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        const Divider(height: 1),
        Material(
          color: Colors.transparent,
          child: ListTile(
            dense: true,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 26,
              vertical: 6,
            ),
            leading: const Icon(
              Icons.tune_rounded,
              size: 19,
              color: InkColors.muted,
            ),
            horizontalTitleGap: 10,
            title: const Text(
              'Planner settings',
              style: TextStyle(fontSize: 13, color: InkColors.muted),
            ),
            onTap: onSettings,
          ),
        ),
      ],
    ),
  );
}
