import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:tingke/core/design/design_tokens.dart';
import 'package:tingke/core/theme/app_theme.dart';
import 'package:tingke/core/theme/ui_style_provider.dart';
import 'package:tingke/features/auth/presentation/pages/login_page.dart';
import 'package:tingke/features/auth/presentation/providers/auth_provider.dart';
import 'package:tingke/features/library/presentation/pages/import_playlist_page.dart';
import 'package:tingke/features/player/presentation/pages/queue_page.dart';
import 'package:tingke/features/player/presentation/screens/player_screen.dart';
import 'package:tingke/features/player/presentation/widgets/mini_player_bar.dart';
import 'package:tingke/features/stats/presentation/providers/listening_stats_provider.dart';
import 'package:tingke/l10n/app_localizations.dart';
import 'package:tingke/models/platform_type.dart';

import '../account/tingke_account_page.dart';
import '../discovery/tingke_discover_page.dart';
import '../l10n/tingke_strings.dart';
import '../timer/focus_timer.dart';
import '../timer/tingke_timer_page.dart';

const Color _tingkeSeed = Color(0xFF0B7A75);

final GlobalKey<ScaffoldMessengerState> tingkeMessengerKey =
    GlobalKey<ScaffoldMessengerState>();

GoRouter createTingkeRouter() {
  return GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(path: '/', builder: (context, state) => const TingkeShell()),
      GoRoute(
        path: '/player',
        builder: (context, state) => const PlayerScreen(),
      ),
      GoRoute(path: '/queue', builder: (context, state) => const QueuePage()),
      GoRoute(
        path: '/login/:platform',
        redirect: (context, state) {
          final platform = PlatformType.tryParse(
            state.pathParameters['platform'],
          );
          return platform == null || !platform.isMusicService ? '/' : null;
        },
        builder: (context, state) => LoginPage(
          platform:
              PlatformType.tryParse(state.pathParameters['platform']) ??
              PlatformType.kugou,
        ),
      ),
      GoRoute(
        path: '/import-playlist',
        builder: (context, state) => const ImportPlaylistPage(),
      ),
    ],
  );
}

final GoRouter tingkeRouter = createTingkeRouter();

ThemeData _tingkeTheme(Brightness brightness) {
  final base = brightness == Brightness.light
      ? AppTheme.light(seedColor: _tingkeSeed)
      : AppTheme.dark(seedColor: _tingkeSeed);
  final surface = ColorScheme.fromSeed(
    seedColor: _tingkeSeed,
    brightness: brightness,
  ).surface;
  return withDesignTokens(
    base.copyWith(scaffoldBackgroundColor: surface),
    UiStyle.material,
  );
}

class TingkeApp extends ConsumerStatefulWidget {
  const TingkeApp({super.key, this.router});

  final GoRouter? router;

  @override
  ConsumerState<TingkeApp> createState() => _TingkeAppState();
}

class _TingkeAppState extends ConsumerState<TingkeApp> {
  late final GoRouter _router = widget.router ?? tingkeRouter;

  @override
  void initState() {
    super.initState();
    // AuthNotifier.init() synchronously writes restoring=true, and creating the
    // playback/statistics providers also touches state. Doing either inside
    // initState runs during ProviderScope's first build and marks the scope
    // dirty, which aborts the frame with `!_dirty`. Start all three only after
    // the first frame has completed.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(ref.read(authProvider.notifier).init());
      ref.read(listeningStatsTrackerProvider);
      ref.read(focusTimerProvider);
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AuthState>(authProvider, (previous, next) {
      final platform = next.expiredPlatform;
      if (platform == null || previous?.expiryNoticeId == next.expiryNoticeId) {
        return;
      }
      final messenger = tingkeMessengerKey.currentState;
      if (messenger == null) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(Tk.sessionExpiredFor(platform.displayName)),
            action: SnackBarAction(
              label: Tk.goLogin,
              onPressed: () => unawaited(_router.push('/login/${platform.name}')),
            ),
          ),
        );
      ref.read(authProvider.notifier).clearExpiryNotice();
    });

    return MaterialApp.router(
      title: Tk.appName,
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: tingkeMessengerKey,
      theme: _tingkeTheme(Brightness.light),
      darkTheme: _tingkeTheme(Brightness.dark),
      themeMode: ThemeMode.system,
      locale: const Locale('zh'),
      supportedLocales: const [Locale('zh')],
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      routerConfig: _router,
    );
  }
}

class TingkeShell extends StatefulWidget {
  const TingkeShell({super.key});

  @override
  State<TingkeShell> createState() => _TingkeShellState();
}

class _TingkeShellState extends State<TingkeShell> {
  int _index = 0;

  static const _tabs = <Widget>[
    TingkeDiscoverPage(),
    TingkeTimerPage(),
    TingkeAccountPage(),
  ];

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      key: const Key('tingke-shell'),
      backgroundColor: cs.surface,
      body: SafeArea(
        bottom: false,
        // Build only the visible tab. The original Tingke providers for
        // favourites/playlists mutate their state as soon as they are created;
        // eagerly building all three tabs inside an IndexedStack triggered a
        // "setState during build" assertion at cold start. Timer state lives
        // in focusTimerProvider, so it survives this switch just fine.
        child: _tabs[_index],
      ),
      bottomNavigationBar: ColoredBox(
        color: cs.surfaceContainer,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const MiniPlayerBar(),
            NavigationBar(
              key: const Key('tingke-bottom-nav'),
              selectedIndex: _index,
              onDestinationSelected: (value) {
                if (value != _index) setState(() => _index = value);
              },
              destinations: const [
                NavigationDestination(
                  key: Key('tingke-nav-discover'),
                  icon: Icon(Icons.explore_outlined),
                  selectedIcon: Icon(Icons.explore_rounded),
                  label: Tk.navDiscover,
                ),
                NavigationDestination(
                  key: Key('tingke-nav-timer'),
                  icon: Icon(Icons.timer_outlined),
                  selectedIcon: Icon(Icons.timer_rounded),
                  label: Tk.navTimer,
                ),
                NavigationDestination(
                  key: Key('tingke-nav-account'),
                  icon: Icon(Icons.person_outline_rounded),
                  selectedIcon: Icon(Icons.person_rounded),
                  label: Tk.navAccount,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
