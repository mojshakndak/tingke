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
import '../glass/tingke_glass.dart';
import '../l10n/tingke_strings.dart';
import '../timer/focus_timer.dart';
import '../settings/tingke_settings_page.dart';
import '../together/tingke_together_page.dart';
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
      GoRoute(
        path: '/settings',
        builder: (context, state) => const TingkeSettingsPage(),
      ),
    ],
  );
}

final GoRouter tingkeRouter = createTingkeRouter();

ThemeData _tingkeTheme(Brightness brightness) {
  final base = brightness == Brightness.light
      ? AppTheme.light(seedColor: _tingkeSeed)
      : AppTheme.dark(seedColor: _tingkeSeed);
  final dark = brightness == Brightness.dark;
  final cardFill = dark
      ? Colors.white.withValues(alpha: 0.075)
      : Colors.white.withValues(alpha: 0.46);
  return withDesignTokens(
    base.copyWith(
      // 全局极光背景由 MaterialApp.builder 提供，页面 Scaffold 保持透明。
      scaffoldBackgroundColor: Colors.transparent,
      cardTheme: CardThemeData(
        color: cardFill,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(
            color: Colors.white.withValues(alpha: dark ? 0.16 : 0.62),
          ),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: Colors.white.withValues(alpha: dark ? 0.14 : 0.5),
      ),
      // 统一的轻量页面过渡：淡入 + 轻微上移与缩放，比默认过渡更柔和。
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: TingkePageTransitionsBuilder(),
          TargetPlatform.iOS: TingkePageTransitionsBuilder(),
          TargetPlatform.macOS: TingkePageTransitionsBuilder(),
          TargetPlatform.windows: TingkePageTransitionsBuilder(),
          TargetPlatform.linux: TingkePageTransitionsBuilder(),
          TargetPlatform.fuchsia: TingkePageTransitionsBuilder(),
        },
      ),
    ),
    UiStyle.material,
  );
}

/// 听刻页面切换过渡：淡入 + 轻微上移与缩放；系统开启“减弱动效”时直接显示。
class TingkePageTransitionsBuilder extends PageTransitionsBuilder {
  const TingkePageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) return child;
    final curved = animation.drive(CurveTween(curve: Curves.easeOutCubic));
    final fade = curved;
    final slide = curved.drive(
      Tween<Offset>(begin: const Offset(0, 0.035), end: Offset.zero),
    );
    final scale = curved.drive(Tween<double>(begin: 0.985, end: 1.0));
    return FadeTransition(
      opacity: fade,
      child: SlideTransition(
        position: slide,
        child: ScaleTransition(scale: scale, child: child),
      ),
    );
  }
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
              onPressed: () =>
                  unawaited(_router.push('/login/${platform.name}')),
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
      builder: (context, child) => Stack(
        fit: StackFit.expand,
        children: [
          // 极光背景是静态的，独立成层后内容重绘不会连带重绘整张背景。
          const RepaintBoundary(child: TingkeAuroraBackdrop()),
          ?child,
        ],
      ),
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

  /// 访问过的 Tab：首次切到某 Tab 时才构建，之后常驻在 IndexedStack 里。
  ///
  /// 之前用 `AnimatedSwitcher` + `ValueKey(index)`，每次切换都会销毁旧页、从零
  /// 重建新页（列表、封面、玻璃面板全部重新布局），切 Tab 时肉眼可见地卡一下，
  /// 滚动位置也会丢。现在每个 Tab 只构建一次、之后保留状态与滚动位置，
  /// 切换只是换一个已缓存图层；冷启动仍然只构建当前 Tab。
  final Set<int> _visited = <int>{0};

  static const _tabs = <Widget>[
    TingkeDiscoverPage(),
    TingkeTogetherPage(),
    TingkeTimerPage(),
    TingkeAccountPage(),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: const Key('tingke-shell'),
      backgroundColor: Colors.transparent,
      body: SafeArea(
        bottom: false,
        child: IndexedStack(
          index: _index,
          sizing: StackFit.expand,
          children: [
            for (var i = 0; i < _tabs.length; i++)
              TickerMode(
                enabled: i == _index,
                child: _visited.contains(i)
                    ? _tabs[i]
                    : const SizedBox.shrink(),
              ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const MiniPlayerBar(),
              const SizedBox(height: 8),
              _TingkeGlassNavBar(
                selectedIndex: _index,
                onSelected: (value) {
                  if (value != _index) {
                    setState(() {
                      _index = value;
                      _visited.add(value);
                    });
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 悬浮液态玻璃底部导航栏（四个 Tab，与 Material 版本共用同样的 key 与文案）。
class _TingkeGlassNavBar extends StatelessWidget {
  const _TingkeGlassNavBar({
    required this.selectedIndex,
    required this.onSelected,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelected;

  static const _items =
      <({Key key, IconData icon, IconData selectedIcon, String label})>[
        (
          key: Key('tingke-nav-discover'),
          icon: Icons.explore_outlined,
          selectedIcon: Icons.explore_rounded,
          label: Tk.navDiscover,
        ),
        (
          key: Key('tingke-nav-together'),
          icon: Icons.headphones_outlined,
          selectedIcon: Icons.headphones_rounded,
          label: Tk.navTogether,
        ),
        (
          key: Key('tingke-nav-timer'),
          icon: Icons.timer_outlined,
          selectedIcon: Icons.timer_rounded,
          label: Tk.navTimer,
        ),
        (
          key: Key('tingke-nav-account'),
          icon: Icons.person_outline_rounded,
          selectedIcon: Icons.person_rounded,
          label: Tk.navAccount,
        ),
      ];

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final cs = Theme.of(context).colorScheme;
    final shape = BorderRadius.circular(30);
    return RepaintBoundary(
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: shape,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: dark ? 0.36 : 0.12),
              blurRadius: 22,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        // 导航栏下方始终是静态极光背景（内容不会滚到它后面），实时模糊
        // 只是白烧 GPU，改用等效的半透明渐变 + 高光描边。
        child: Container(
          key: const Key('tingke-bottom-nav'),
          height: 62,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
          decoration: BoxDecoration(
            borderRadius: shape,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: dark
                  ? [
                      Colors.white.withValues(alpha: 0.10),
                      Colors.white.withValues(alpha: 0.05),
                    ]
                  : [
                      Colors.white.withValues(alpha: 0.62),
                      Colors.white.withValues(alpha: 0.38),
                    ],
            ),
            border: Border.all(
              color: Colors.white.withValues(alpha: dark ? 0.18 : 0.75),
            ),
          ),
          child: Row(
            children: [
              for (var i = 0; i < _items.length; i++)
                Expanded(
                  child: _TingkeGlassNavItem(
                    key: _items[i].key,
                    icon: selectedIndex == i
                        ? _items[i].selectedIcon
                        : _items[i].icon,
                    label: _items[i].label,
                    selected: selectedIndex == i,
                    onTap: () => onSelected(i),
                    cs: cs,
                    dark: dark,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TingkeGlassNavItem extends StatelessWidget {
  const _TingkeGlassNavItem({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    required this.cs,
    required this.dark,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final ColorScheme cs;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final color = selected
        ? cs.primary
        : (dark ? Colors.white70 : const Color(0xFF33413F));
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(24),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            color: selected
                ? cs.primary.withValues(alpha: dark ? 0.24 : 0.14)
                : Colors.transparent,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedScale(
                scale: selected ? 1.0 : 0.9,
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                child: Icon(icon, size: 22, color: color),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
