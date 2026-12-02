import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'core/theme.dart';
import 'data/settings.dart';
import 'domain/command.dart';
import 'features/activities/activities_screen.dart';
import 'features/day/day_screen.dart';
import 'features/now/now_screen.dart';
import 'features/past/past_screen.dart';
import 'features/settings/settings_screen.dart';
import 'features/switcher/switcher_sheet.dart';
import 'state/providers.dart';

/// Runs a command that came from outside the widget tree (deep link, quick action, notification tap, iOS intent).
typedef CommandSink = void Function(Command);

GoRouter buildRouter(CommandSink onCommand) => GoRouter(
  initialLocation: '/',
  // Deep links (kalachakra://start/<id>, kalachakra://stop, …) are commands, not pages: run them, stay on Now.
  onEnter: (context, current, next, router) {
    final uri = next.uri;
    final cmd = uri.scheme == 'kalachakra' || const {'start', 'stop', 'previous', 'switch'}.contains(uri.pathSegments.firstOrNull)
        ? Command.fromUri(uri)
        : null;
    if (cmd == null) return const Allow();
    return Block.then(() {
      onCommand(cmd);
      router.go('/');
    });
  },
  routes: [
    StatefulShellRoute.indexedStack(
      builder: (context, state, shell) => HomeShell(shell: shell),
      branches: [
        StatefulShellBranch(
          routes: [GoRoute(path: '/', builder: (_, _) => const NowScreen())],
        ),
        StatefulShellBranch(
          routes: [GoRoute(path: '/today', builder: (_, _) => const DayScreen())],
        ),
        StatefulShellBranch(
          routes: [GoRoute(path: '/past', builder: (_, _) => const PastScreen())],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/more',
              builder: (_, _) => const SettingsScreen(),
              routes: [GoRoute(path: 'activities', builder: (_, _) => const ActivitiesScreen())],
            ),
          ],
        ),
      ],
    ),
  ],
);

class KalachakraApp extends ConsumerWidget {
  const KalachakraApp({super.key, required this.router});
  final GoRouter router;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = ref.watch(settingsProvider.select((s) => s.value?.theme ?? ThemePref.system));
    return MaterialApp.router(
      title: 'Kālacakra',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: switch (theme) {
        ThemePref.system => ThemeMode.system,
        ThemePref.light => ThemeMode.light,
        ThemePref.dark => ThemeMode.dark,
      },
      routerConfig: router,
    );
  }
}

/// The bottom navigation, and the one place that answers "show the switcher" requests from outside the tree.
class HomeShell extends ConsumerWidget {
  const HomeShell({super.key, required this.shell});
  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(switcherRequestProvider, (_, _) {
      if (shell.currentIndex != 0) shell.goBranch(0);
      showSwitcher(context);
    });
    return Scaffold(
      body: shell,
      bottomNavigationBar: NavigationBar(
        selectedIndex: shell.currentIndex,
        onDestinationSelected: (i) => shell.goBranch(i, initialLocation: i == shell.currentIndex),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.radio_button_checked_outlined), selectedIcon: Icon(Icons.radio_button_checked), label: 'Now'),
          NavigationDestination(icon: Icon(Icons.view_timeline_outlined), selectedIcon: Icon(Icons.view_timeline), label: 'Today'),
          NavigationDestination(icon: Icon(Icons.insights_outlined), selectedIcon: Icon(Icons.insights), label: 'Past'),
          NavigationDestination(icon: Icon(Icons.tune_outlined), selectedIcon: Icon(Icons.tune), label: 'More'),
        ],
      ),
    );
  }
}
