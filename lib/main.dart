import 'package:cupertino_ui/cupertino_ui.dart' as ios;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import 'design.dart';
import 'events/event_bar.dart';
import 'events/event_book.dart';
import 'features/budget_page.dart';
import 'features/calendar_page.dart';
import 'features/guests_page.dart';
import 'features/organizer_pages.dart';
import 'mobile.dart';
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

class _EverafterBootstrapState extends State<EverafterBootstrap>
    with WidgetsBindingObserver {
  late Future<EventBook> _plan;
  EventBook? _book;
  PlannerStore? _temporary;
  bool _visible(AppLifecycleState? state) =>
      state == null ||
      state == AppLifecycleState.resumed ||
      state == AppLifecycleState.inactive;

  Future<EventBook> _load() async {
    final book = await EventBook.open(
      raw: await loadPlan(),
      write: writePlan,
      ownerSetup: await readHostSetup(),
      visible: _visible(WidgetsBinding.instance.lifecycleState),
    );
    if (!mounted) {
      book.dispose();
    } else {
      _book = book;
      final state = WidgetsBinding.instance.lifecycleState;
      if (state != null) didChangeAppLifecycleState(state);
    }
    return book;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _plan = _load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _book?.visible(_visible(state));
    _book?.pause(
      state == AppLifecycleState.paused || state == AppLifecycleState.detached,
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _book?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<EventBook>(
    future: _plan,
    builder: (context, snapshot) {
      if (_temporary != null) return EverafterApp(store: _temporary!);
      if (snapshot.hasData) {
        final book = snapshot.requireData;
        return EverafterApp(store: book.active.store, book: book);
      }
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
                        () => _temporary = PlannerStore.sample()..storageError = 'Temporary session. Copy a backup to keep your changes.',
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

class _EditorObserver extends NavigatorObserver {
  _EditorObserver(this.book);
  final EventBook book;
  @override
  void didChangeTop(Route<dynamic> topRoute, Route<dynamic>? previousTopRoute) {
    book.editing(
      !topRoute.isFirst && topRoute.settings.name != 'event-presence',
    );
  }
}

class EverafterApp extends StatelessWidget {
  const EverafterApp({super.key, required this.store, this.book});
  final EventBook? book;
  final PlannerStore store;
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'Everafter · Event planner',
    theme: plannerTheme(),
    builder: (context, child) {
      if (!usePhoneLayout(context)) return child!;
      return AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.dark.copyWith(
          statusBarColor: Colors.transparent,
          systemNavigationBarColor: Colors.transparent,
          systemNavigationBarIconBrightness: Brightness.dark,
        ),
        child: child!,
      );
    },
    navigatorObservers: [if (book != null) _EditorObserver(book!)],
    home: book == null
        ? PlannerShell(store: store)
        : ListenableBuilder(
            listenable: book!,
            builder: (context, _) {
              final current = book!.active;
              return ScaffoldMessenger(
                key: ValueKey(current.id),
                child: current.status == EventSync.denied
                    ? LostAccess(book: book!)
                    : PlannerShell(store: current.store, book: book),
              );
            },
          ),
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

  BottomNavigationBarItem get appleItem {
    final (normal, selected) = switch (this) {
      budget => (
        ios.CupertinoIcons.creditcard,
        ios.CupertinoIcons.creditcard_fill,
      ),
      calendar => (
        ios.CupertinoIcons.calendar,
        ios.CupertinoIcons.calendar_today,
      ),
      tasks => (
        ios.CupertinoIcons.checkmark_circle,
        ios.CupertinoIcons.checkmark_circle_fill,
      ),
      notes => (ios.CupertinoIcons.doc_text, ios.CupertinoIcons.doc_text_fill),
      guests => (ios.CupertinoIcons.person_2, ios.CupertinoIcons.person_2_fill),
    };
    return BottomNavigationBarItem(
      icon: Icon(normal),
      activeIcon: Icon(selected),
      label: label,
    );
  }
}

class PlannerShell extends StatefulWidget {
  const PlannerShell({super.key, required this.store, this.book});
  final EventBook? book;
  final PlannerStore store;
  @override
  State<PlannerShell> createState() => _PlannerShellState();
}

class _PlannerShellState extends State<PlannerShell> {
  var _tab = PlannerTab.budget;
  final _visited = {PlannerTab.budget};
  final _scroll = {
    for (final tab in PlannerTab.values) tab: ScrollController(),
  };

  @override
  void initState() {
    super.initState();
    widget.book?.addListener(_checkAccess);
  }

  @override
  void didUpdateWidget(PlannerShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.book != widget.book) {
      oldWidget.book?.removeListener(_checkAccess);
      widget.book?.addListener(_checkAccess);
    }
  }

  // Dismiss editors showing a revoked plan as the locked view replaces it.
  void _checkAccess() {
    final current = widget.book?.active;
    if (current?.store == widget.store && current?.status == EventSync.denied) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
  }

  @override
  void dispose() {
    widget.book?.removeListener(_checkAccess);
    for (final controller in _scroll.values) {
      controller.dispose();
    }
    super.dispose();
  }

  void _settings() => showPlannerSettings(
    context,
    widget.store,
    eventMode: widget.book != null,
    shared: widget.book?.active.shared ?? false,
  );
  void _go(PlannerTab value) {
    final phone = usePhoneLayout(context);
    if (phone) FocusScope.of(context).unfocus();
    if (_tab == value) {
      final scroll = _scroll[value]!;
      if (phone && scroll.hasClients) {
        if (MediaQuery.disableAnimationsOf(context)) {
          scroll.jumpTo(0);
        } else {
          scroll.animateTo(
            0,
            duration: const Duration(milliseconds: 270),
            curve: Curves.easeOutCubic,
          );
        }
      }
      return;
    }
    setState(() {
      _visited.add(value);
      _tab = value;
    });
  }

  Widget _page(PlannerTab tab) {
    if (!_visited.contains(tab)) return const SizedBox.shrink();
    final store = widget.store;
    return TickerMode(
      enabled: tab == _tab,
      child: ExcludeFocus(
        excluding: tab != _tab,
        child: PrimaryScrollController(
          controller: _scroll[tab]!,
          child: switch (tab) {
            PlannerTab.budget => BudgetPage(store: store),
            PlannerTab.calendar => CalendarPage(store: store),
            PlannerTab.tasks => TasksPage(store: store),
            PlannerTab.notes => NotesPage(store: store),
            PlannerTab.guests => GuestsPage(store: store),
          },
        ),
      ),
    );
  }

  Widget _navigation(bool phone, bool short) {
    void select(int i) => _go(PlannerTab.values[i]);
    if (phone && isAppleMobile(context)) {
      return SafeArea(
        top: false,
        bottom: false,
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.2,
          child: ios.CupertinoTabBar(
            backgroundColor: InkColors.surface,
            activeColor: InkColors.plum,
            inactiveColor: InkColors.muted,
            height: short ? 48 : 54,
            iconSize: short ? 22 : 25,
            border: const Border(
              top: BorderSide(color: InkColors.line, width: 0.5),
            ),
            currentIndex: _tab.index,
            onTap: select,
            items: [for (final tab in PlannerTab.values) tab.appleItem],
          ),
        ),
      );
    }
    return NavigationBar(
      backgroundColor: InkColors.surface,
      surfaceTintColor: Colors.transparent,
      indicatorColor: InkColors.pale,
      height: phone && short ? 60 : 68,
      selectedIndex: _tab.index,
      onDestinationSelected: select,
      labelTextStyle: phone
          ? WidgetStateProperty.resolveWith((states) {
              final active = states.contains(WidgetState.selected);
              return TextStyle(
                color: active ? InkColors.plum : InkColors.muted,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                fontSize: MediaQuery.sizeOf(context).width < 360 ? 11 : 12,
                height: 1.1,
                letterSpacing: 0,
              );
            })
          : null,
      destinations: [
        for (final item in PlannerTab.values)
          NavigationDestination(
            icon: Icon(item.icon),
            selectedIcon: Icon(item.activeIcon, color: InkColors.plum),
            label: item.label,
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    return LayoutBuilder(
      builder: (context, box) {
        // A landscape phone can be wide but too short for the sidebar.
        final insets = MediaQuery.paddingOf(context);
        final phone = usePhoneLayout(context);
        final short = box.maxHeight - insets.vertical < 480;
        final desktop =
            !phone && box.maxWidth - insets.horizontal >= 820 && !short;
        final keyboard = phone && MediaQuery.viewInsetsOf(context).bottom > 0;
        final backToBudget =
            phone && !isAppleMobile(context) && _tab != PlannerTab.budget;
        return PopScope(
          canPop: !backToBudget,
          onPopInvokedWithResult: (popped, _) {
            if (!popped && backToBudget) _go(PlannerTab.budget);
          },
          child: Scaffold(
            bottomNavigationBar: desktop || keyboard
                ? null
                : _navigation(phone, short),
            body: SafeArea(
              bottom: desktop,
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
                        if (widget.book != null) ...[
                          if (!keyboard)
                            EventBar(
                              book: widget.book!,
                              wide: desktop,
                              settings: _settings,
                            ),
                          if (!keyboard) EventNotice(book: widget.book!),
                        ] else if (phone)
                          _PhoneBar(
                            store: store,
                            onSettings: _settings,
                            compact: keyboard,
                          )
                        else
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
                                    padding: EdgeInsets.symmetric(
                                      horizontal: 9,
                                    ),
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
                                        size: store.storageError == null
                                            ? 6
                                            : 16,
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
                                    icon: const Icon(
                                      Icons.tune_rounded,
                                      size: 20,
                                    ),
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
                                        if (!phone)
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
                          child: GestureDetector(
                            behavior: HitTestBehavior.translucent,
                            excludeFromSemantics: true,
                            onTap: keyboard
                                ? () => FocusScope.of(context).unfocus()
                                : null,
                            child: IndexedStack(
                              index: _tab.index,
                              children: [
                                for (final item in PlannerTab.values)
                                  _page(item),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _PhoneBar extends StatelessWidget {
  const _PhoneBar({
    required this.store,
    required this.onSettings,
    required this.compact,
  });
  final PlannerStore store;
  final VoidCallback onSettings;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final apple = isAppleMobile(context);
    if (compact) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(left: 18, right: 6),
      child: Row(
        children: [
          const FlowerMark(size: 27),
          const SizedBox(width: 7),
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  'Everafter',
                  style: titleStyle(23).copyWith(color: InkColors.plum),
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          ListenableBuilder(
            listenable: store,
            builder: (_, _) {
              final error = store.storageError != null;
              final status = error
                  ? 'Unsaved'
                  : store.saving
                  ? 'Saving…'
                  : 'Saved';
              return Semantics(
                label: error || store.saving ? status : 'Saved on this device',
                excludeSemantics: true,
                child: Row(
                  children: [
                    Icon(
                      error
                          ? Icons.warning_amber_rounded
                          : store.saving
                          ? Icons.sync_rounded
                          : apple
                          ? ios.CupertinoIcons.checkmark_circle
                          : Icons.check_circle_outline_rounded,
                      size: 16,
                      color: error ? InkColors.rose : InkColors.sage,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      status,
                      style: TextStyle(
                        fontSize: 12,
                        color: error ? InkColors.rose : InkColors.sage,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(width: 3),
          IconButton(
            tooltip: 'Planner settings',
            onPressed: onSettings,
            color: InkColors.plum,
            icon: Icon(
              apple ? ios.CupertinoIcons.gear_alt : Icons.settings_outlined,
              size: 23,
            ),
          ),
        ],
      ),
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
                                    ? 'Set event date'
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
