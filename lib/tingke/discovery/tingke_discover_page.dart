import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:tingke/core/source_priority/source_priority.dart';
import 'package:tingke/core/theme/platform_accent.dart';
import 'package:tingke/core/widgets/song_cover.dart';
import 'package:tingke/core/widgets/song_row.dart';
import 'package:tingke/features/auth/presentation/providers/auth_provider.dart';
import 'package:tingke/features/discovery/domain/listening_scene.dart';
import 'package:tingke/features/library/presentation/providers/platform_playlists_provider.dart';
import 'package:tingke/features/player/presentation/providers/player_provider.dart';
import 'package:tingke/features/search/presentation/providers/aggregated_search_provider.dart';
import 'package:tingke/models/platform_type.dart';
import 'package:tingke/models/playlist.dart';
import 'package:tingke/models/song.dart';
import 'package:tingke/platform/base/platform_registry.dart';

import '../account/tingke_account_page.dart' show showPlaylistSongsSheet;
import '../glass/tingke_glass.dart';
import '../l10n/tingke_strings.dart';
import 'album_palette.dart';
import 'l10n/recommendation_strings.dart';
import 'playlist_recommendations.dart';
import 'tingke_recommendations.dart';
import 'tingke_scene_controller.dart';
import 'tingke_scenes.dart';

final tingkeSearchProvider =
    StateNotifierProvider.autoDispose<
      AggregatedSearchNotifier,
      AggregatedSearchState
    >(
      (ref) => AggregatedSearchNotifier(
        supportedTypes: PlatformRegistry.supportedTypes
            .where((type) => type.isMusicService)
            .toList(),
        searchOrder: () => ref.read(sourcePriorityProvider).searchOrder,
      ),
    );

class TingkeDiscoverPage extends ConsumerStatefulWidget {
  const TingkeDiscoverPage({super.key});

  @override
  ConsumerState<TingkeDiscoverPage> createState() => _TingkeDiscoverPageState();
}

class _TingkeDiscoverPageState extends ConsumerState<TingkeDiscoverPage> {
  final _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(
          ref.read(tingkeRecommendationsProvider.notifier).ensureLoaded(),
        );
        unawaited(
          ref.read(tingkeRecommendedPlaylistsProvider.notifier).ensureLoaded(),
        );
      }
    });
  }

  Future<void> _refreshRecommendations() async {
    // 歌曲与歌单一起换一批（歌单来自推荐源顺位第一位的可用源）。
    await Future.wait([
      ref.read(tingkeRecommendationsProvider.notifier).refresh(),
      ref.read(tingkeRecommendedPlaylistsProvider.notifier).refresh(),
    ]);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final query = _searchController.text.trim();
    if (query.isEmpty) return;
    FocusScope.of(context).unfocus();
    await ref.read(tingkeSearchProvider.notifier).search(query);
  }

  Future<void> _refresh() async {
    if (ref.read(tingkeSearchProvider).query.isNotEmpty) {
      await _search();
      return;
    }
    await _refreshRecommendations();
  }

  bool _anyLoggedIn(AuthState auth) {
    return PlatformType.musicServices.any(auth.isLoggedIn);
  }

  Future<void> _playScene(ListeningScene scene) async {
    final label = listeningSceneLabel(context, scene);
    final message = await ref
        .read(tingkeSceneProvider.notifier)
        .play(scene, label: label);
    if (message != null && mounted) {
      _showMessage(message);
    }
  }

  Future<void> _showLoginSheet() async {
    final platform = await showModalBottomSheet<PlatformType>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final item in PlatformType.musicServices)
              ListTile(
                leading: CircleAvatar(
                  backgroundColor: PlatformAccent.neutralColorOf(item)
                      .withValues(alpha: 0.15),
                  child: Icon(
                    PlatformAccent.iconOf(item),
                    color: PlatformAccent.neutralColorOf(item),
                  ),
                ),
                title: Text(item.displayName),
                subtitle: Text(Tk.loginFor(item.displayName)),
                onTap: () => Navigator.of(sheetContext).pop(item),
              ),
          ],
        ),
      ),
    );
    if (!mounted || platform == null) return;
    await context.push('/login/${platform.name}');
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final auth = ref.watch(authProvider);
    final search = ref.watch(tingkeSearchProvider);
    final loggedIn = _anyLoggedIn(auth);
    final rec = ref.watch(tingkeRecommendationsProvider);
    final playlistRec = ref.watch(tingkeRecommendedPlaylistsProvider);
    final sceneState = ref.watch(tingkeSceneProvider);
    final titleColor = dark ? Colors.white : const Color(0xFF10201E);

    // 用 sliver 拆分各区块：搜索结果是 SliverList（只构建/绘制视口内的行），
    // 顶部与首页卡片各自成为独立 sliver，滚出屏幕后不再参与绘制。
    // 之前整页是一个 `ListView(children:)`，搜索结果 30~60 行全部塞在同一个
    // Column 里，滚动时每帧都要把整列画一遍，长列表明显发涩。
    return RefreshIndicator(
      onRefresh: _refresh,
      color: cs.primary,
      backgroundColor: dark ? const Color(0xFF122228) : Colors.white,
      child: CustomScrollView(
        key: const Key('tingke-discover-list'),
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          Tk.navDiscover,
                          style: textTheme.headlineLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.6,
                            color: titleColor,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      TingkeGlassCircleButton(
                        key: const Key('tingke-settings-button'),
                        icon: Icons.settings_rounded,
                        tooltip: Tk.settingsTitle,
                        onPressed: () => unawaited(context.push('/settings')),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  TingkeGlassPanel(
                    radius: 26,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    blurSigma: 20,
                    child: TextField(
                      key: const Key('tingke-search-field'),
                      controller: _searchController,
                      textInputAction: TextInputAction.search,
                      style: TextStyle(color: titleColor),
                      onChanged: (value) {
                        final query = ref.read(tingkeSearchProvider).query;
                        if (query.isNotEmpty && query != value.trim()) {
                          ref.read(tingkeSearchProvider.notifier).clear();
                        }
                      },
                      onSubmitted: (_) => unawaited(_search()),
                      decoration: InputDecoration(
                        hintText: Tk.searchHint,
                        hintStyle: TextStyle(
                          color: titleColor.withValues(alpha: 0.55),
                        ),
                        prefixIcon: IconButton(
                          tooltip: Tk.searchAction,
                          onPressed: () => unawaited(_search()),
                          icon: const Icon(Icons.search_rounded),
                        ),
                        suffixIcon: ValueListenableBuilder<TextEditingValue>(
                          valueListenable: _searchController,
                          builder: (context, value, _) => value.text.isEmpty
                              ? const SizedBox.shrink()
                              : IconButton(
                                  tooltip: Tk.searchClear,
                                  onPressed: () {
                                    _searchController.clear();
                                    ref
                                        .read(tingkeSearchProvider.notifier)
                                        .clear();
                                    FocusScope.of(context).unfocus();
                                  },
                                  icon: const Icon(Icons.clear_rounded),
                                ),
                        ),
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        contentPadding: const EdgeInsets.symmetric(
                          vertical: 14,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
              ),
            ),
          ),
          if (search.query.isNotEmpty)
            _SearchResults(state: search, onRetry: _search)
          else ...[
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (auth.restoring)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 12),
                        child: LinearProgressIndicator(),
                      ),
                    if (!loggedIn && !auth.restoring) ...[
                      _LoginCard(onPressed: () => unawaited(_showLoginSheet())),
                      const SizedBox(height: 16),
                    ],
                    _RecommendationCard(
                      state: rec,
                      playlists: playlistRec,
                      onRefresh: () => unawaited(_refreshRecommendations()),
                    ),
                  ],
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              sliver: SliverToBoxAdapter(
                child: TingkeGlassPanel(
                  radius: 28,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const TingkeGlassIconBadge(
                            icon: Icons.shuffle_rounded,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              Tk.sceneTitle,
                              style: textTheme.titleLarge?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: titleColor,
                              ),
                            ),
                          ),
                          if (sceneState.loading)
                            const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final scene in tingkeScenes)
                            _GlassSceneChip(
                              key: ValueKey('tingke-scene-${scene.id}'),
                              scene: scene,
                              selected: sceneState.selectedSceneId == scene.id,
                              enabled: !sceneState.loading,
                              onTap: () => unawaited(_playScene(scene)),
                            ),
                        ],
                      ),
                      if (sceneState.loading) ...[
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              Tk.sceneLoading,
                              style: textTheme.bodySmall?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ],
                      if (sceneState.error != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          sceneState.error!,
                          style: textTheme.bodySmall?.copyWith(color: cs.error),
                        ),
                      ],
                      if (!sceneState.loading &&
                          sceneState.error == null &&
                          sceneState.songs.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Text(
                          Tk.scenePlaying(
                            sceneState.label,
                            sceneState.songs.length,
                          ),
                          style: textTheme.bodyMedium?.copyWith(
                            color: cs.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          Tk.sceneQueueSummary(
                            math.min(sceneState.songs.length, 8),
                            sceneState.songs.length,
                          ),
                          style: textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 6),
                        for (
                          var i = 0;
                          i < sceneState.songs.length && i < 8;
                          i++
                        ) ...[
                          if (i > 0)
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 3,
                              ),
                              child: Divider(
                                height: 1,
                                thickness: 1,
                                color: Colors.white.withValues(
                                  alpha: dark ? 0.14 : 0.55,
                                ),
                              ),
                            ),
                          _AlbumTintedSongRow(
                            key: ValueKey(
                              'scene-song-${sceneState.songs[i].platform.name}-${sceneState.songs[i].id}',
                            ),
                            song: sceneState.songs[i],
                            index: i + 1,
                            onTap: () {
                              unawaited(
                                ref
                                    .read(playerProvider.notifier)
                                    .playShuffled(sceneState.songs),
                              );
                            },
                          ),
                        ],
                      ],
                      if (sceneState.playlists.isNotEmpty) ...[
                        const SizedBox(height: 14),
                        _PlaylistRecommendationStrip(
                          listKey: ValueKey(
                            'tingke-scene-playlists-${sceneState.selectedSceneId}',
                          ),
                          title: Tk.discoverScenePlaylistsTitle,
                          playlists: sceneState.playlists,
                          sourceLabel: sceneState.playlistSource?.displayName,
                          onTap: (playlist) => unawaited(
                            _openPlaylistSheet(context, ref, playlist),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
          const SliverToBoxAdapter(child: SizedBox(height: 36)),
        ],
      ),
    );
  }
}

class _GlassSceneChip extends StatelessWidget {
  const _GlassSceneChip({
    super.key,
    required this.scene,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final ListeningScene scene;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final cs = Theme.of(context).colorScheme;
    final labelColor = selected
        ? Colors.white
        : (dark ? Colors.white : const Color(0xFF10201E));
    return ChoiceChip(
      avatar: Icon(
        scene.icon,
        size: 18,
        color: selected ? Colors.white : cs.primary,
      ),
      label: Text(listeningSceneLabel(context, scene)),
      selected: selected,
      onSelected: enabled ? (_) => onTap() : null,
      showCheckmark: false,
      elevation: 0,
      pressElevation: 0,
      backgroundColor: dark
          ? Colors.white.withValues(alpha: 0.10)
          : Colors.white.withValues(alpha: 0.55),
      selectedColor: cs.primary.withValues(alpha: dark ? 0.72 : 0.9),
      labelStyle: TextStyle(
        color: labelColor,
        fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
        fontSize: 13,
      ),
      side: BorderSide(
        color: selected
            ? Colors.white.withValues(alpha: 0.35)
            : Colors.white.withValues(alpha: dark ? 0.18 : 0.75),
        width: 1,
      ),
      shape: const StadiumBorder(),
      visualDensity: VisualDensity.compact,
    );
  }
}

class _SearchResults extends ConsumerWidget {
  const _SearchResults({required this.state, required this.onRetry});

  final AggregatedSearchState state;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final songs = state.playableSongs;
    final theme = Theme.of(context);
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      sliver: SliverMainAxisGroup(
        slivers: [
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  Tk.searchResults(state.query),
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                if (state.playlists.isNotEmpty) ...[
                  _PlaylistRecommendationStrip(
                    listKey: ValueKey('tingke-search-playlists-${state.query}'),
                    title: Tk.searchPlaylistsTitle,
                    playlists: state.playlists,
                    sourceLabel: null,
                    showPlatformInSubtitle: true,
                    onTap: (playlist) =>
                        unawaited(_openPlaylistSheet(context, ref, playlist)),
                  ),
                  const SizedBox(height: 16),
                ],
              ],
            ),
          ),
          if (state.isLoading)
            const SliverToBoxAdapter(child: LinearProgressIndicator())
          else if (state.error != null)
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    state.error!,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                  TextButton(onPressed: onRetry, child: const Text(Tk.retry)),
                ],
              ),
            )
          else if (songs.isEmpty)
            const SliverToBoxAdapter(child: Text(Tk.searchEmpty))
          else ...[
            SliverList.builder(
              itemCount: songs.length,
              itemBuilder: (context, index) {
                final song = songs[index];
                return SongRow(
                  key: ValueKey('search-song-${song.dedupeKey}'),
                  song: song,
                  showPlatformBadge: true,
                  showLikeButton: true,
                  onTap: () => unawaited(
                    ref
                        .read(playerProvider.notifier)
                        .playPlaylist(songs, startIndex: index),
                  ),
                );
              },
            ),
            if (state.isLoadingMore)
              const SliverToBoxAdapter(child: LinearProgressIndicator())
            else if (state.hasMore)
              SliverToBoxAdapter(
                child: Center(
                  child: OutlinedButton(
                    onPressed: () => unawaited(
                      ref.read(tingkeSearchProvider.notifier).loadMore(),
                    ),
                    child: const Text(Tk.searchLoadMore),
                  ),
                ),
              )
            else if (state.errorsByPlatform.isNotEmpty)
              const SliverToBoxAdapter(child: Text(Tk.searchMoreFailed)),
          ],
        ],
      ),
    );
  }
}

class _LoginCard extends StatelessWidget {
  const _LoginCard({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return TingkeGlassPanel(
      radius: 28,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF0B7A75), Color(0xFF4F7BFF)],
              ),
              boxShadow: [
                BoxShadow(
                  color: cs.primary.withValues(alpha: 0.3),
                  blurRadius: 14,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: const Icon(
              Icons.link_rounded,
              color: Colors.white,
              size: 24,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  Tk.connectTitle,
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 3),
                Text(
                  RecommendationStrings.connectBody,
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: cs.onSurfaceVariant, height: 1.4),
                ),
                const SizedBox(height: 10),
                FilledButton.icon(
                  onPressed: onPressed,
                  style: FilledButton.styleFrom(
                    shape: const StadiumBorder(),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                  ),
                  icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                  label: const Text(Tk.loginChoose),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RecommendationCard extends ConsumerWidget {
  const _RecommendationCard({
    required this.state,
    required this.playlists,
    required this.onRefresh,
  });

  final TingkeRecommendationState state;
  final TingkePlaylistRecommendationState playlists;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final songs = state.songs;
    final message = state.isLoading
        ? RecommendationStrings.loading
        : switch (state.feedback) {
            RecommendationFeedback.updated => RecommendationStrings.updated,
            RecommendationFeedback.unavailable =>
              RecommendationStrings.unavailable,
            RecommendationFeedback.keptPrevious =>
              RecommendationStrings.keptPrevious,
            RecommendationFeedback.noNewSongs =>
              RecommendationStrings.noNewSongs,
            null => null,
          };
    return TingkeGlassPanel(
      radius: 28,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 8, 6),
            child: Row(
              children: [
                const TingkeGlassIconBadge(icon: Icons.auto_awesome_outlined),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    RecommendationStrings.title,
                    style: textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: dark ? Colors.white : const Color(0xFF10201E),
                    ),
                  ),
                ),
                TextButton.icon(
                  label: const Text(RecommendationStrings.refresh),
                  onPressed: state.isLoading ? null : onRefresh,
                  icon: state.isLoading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh_rounded),
                ),
              ],
            ),
          ),
          if (state.isLoading)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: LinearProgressIndicator(),
            ),
          if (message != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  message,
                  style: textTheme.bodyMedium?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          if (songs.isNotEmpty) ...[
            RepaintBoundary(
              child: SizedBox(
                key: const Key('tingke-recommendation-carousel'),
                height: 128 + MediaQuery.textScalerOf(context).scale(48),
                child: ListView.builder(
                  key: ValueKey(state.revision),
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(
                    parent: AlwaysScrollableScrollPhysics(),
                  ),
                  itemExtent: 156,
                  padding: const EdgeInsets.only(left: 16, right: 6),
                  itemCount: songs.length,
                  itemBuilder: (context, index) => Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: _RecommendedSongTile(
                      song: songs[index],
                      onPlay: () => unawaited(
                        ref
                            .read(playerProvider.notifier)
                            .playPlaylist(songs, startIndex: index),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),
          ],
          if (playlists.playlists.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 2, 0, 16),
              child: _PlaylistRecommendationStrip(
                listKey: ValueKey(
                  'tingke-recommended-playlists-${playlists.revision}',
                ),
                title: Tk.discoverRecommendedPlaylistsTitle,
                playlists: playlists.playlists,
                sourceLabel: playlists.source?.displayName,
                onTap: (playlist) =>
                    unawaited(_openPlaylistSheet(context, ref, playlist)),
              ),
            ),
        ],
      ),
    );
  }
}

/// 打开推荐歌单的歌曲弹层（与账号页歌单展示同一套 UI）。
Future<void> _openPlaylistSheet(
  BuildContext context,
  WidgetRef ref,
  Playlist playlist,
) async {
  final future = ref
      .read(platformPlaylistsProvider.notifier)
      .loadSongs(playlist);
  await showPlaylistSongsSheet(
    context,
    title: playlist.name,
    songsFuture: future,
    copyName: playlist.name,
  );
}

/// 横向歌单推荐条：封面 + 名称 + 创建者/歌曲数，点击打开歌曲弹层。
class _PlaylistRecommendationStrip extends StatelessWidget {
  const _PlaylistRecommendationStrip({
    required this.listKey,
    required this.title,
    required this.playlists,
    required this.sourceLabel,
    required this.onTap,
    this.showPlatformInSubtitle = false,
  });

  final Key listKey;
  final String title;
  final List<Playlist> playlists;
  final String? sourceLabel;
  final void Function(Playlist playlist) onTap;

  /// 搜索结果来自多个平台时，在每张歌单下面标出来源平台。
  final bool showPlatformInSubtitle;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final titleColor = dark ? Colors.white : const Color(0xFF10201E);
    final source = sourceLabel?.trim() ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.queue_music_rounded, size: 18, color: cs.primary),
            const SizedBox(width: 6),
            Text(
              title,
              style: textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: titleColor,
              ),
            ),
            if (source.isNotEmpty) ...[
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  Tk.discoverPlaylistFromSource(source),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 180,
          child: ListView.builder(
            key: listKey,
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            itemExtent: 126,
            itemCount: playlists.length,
            itemBuilder: (context, index) {
              final playlist = playlists[index];
              final creator = playlist.creatorName?.trim() ?? '';
              final subtitle = [
                if (showPlatformInSubtitle) playlist.platform.displayName,
                if (creator.isNotEmpty) creator,
                Tk.playlistSongCount(playlist.songCount),
              ].join(' · ');
              return Padding(
                padding: const EdgeInsets.only(right: 12),
                child: InkWell(
                  key: ValueKey(
                    'playlist-rec-${playlist.platform.name}-${playlist.id}',
                  ),
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => onTap(playlist),
                  child: SizedBox(
                    width: 114,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SongCover(
                          url: playlist.coverUrl,
                          size: 114,
                          radius: 16,
                          accent: cs.primary,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          playlist.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: titleColor,
                            height: 1.2,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _RecommendedSongTile extends StatefulWidget {
  const _RecommendedSongTile({required this.song, required this.onPlay});

  final Song song;
  final VoidCallback onPlay;

  @override
  State<_RecommendedSongTile> createState() => _RecommendedSongTileState();
}

class _RecommendedSongTileState extends State<_RecommendedSongTile> {
  late Color _tint;

  @override
  void initState() {
    super.initState();
    _tint = _fallbackTint(widget.song);
    _loadAlbumColor();
  }

  @override
  void didUpdateWidget(covariant _RecommendedSongTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.song.id != widget.song.id ||
        oldWidget.song.platform != widget.song.platform ||
        oldWidget.song.coverUrl != widget.song.coverUrl) {
      _tint = _fallbackTint(widget.song);
      _loadAlbumColor();
    }
  }

  Color _fallbackTint(Song song) {
    return AlbumPalette.fallbackColor(
      '${song.id}|${song.name}|${song.platform.name}',
    );
  }

  Future<void> _loadAlbumColor() async {
    final song = widget.song;
    final color = await AlbumPalette.colorFor(song.coverUrl);
    if (!mounted || color == null) return;
    if (widget.song.id != song.id || widget.song.platform != song.platform) {
      return;
    }
    setState(() => _tint = color);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final cs = theme.colorScheme;
    final tint = _tint;
    final baseTop = Color.alphaBlend(
      tint.withValues(alpha: dark ? 0.42 : 0.32),
      dark ? const Color(0xCC16242C) : const Color(0xD9FFFFFF),
    );
    final baseBottom = Color.alphaBlend(
      tint.withValues(alpha: dark ? 0.20 : 0.14),
      dark ? const Color(0xCC101C24) : const Color(0xD9FFFFFF),
    );
    final titleColor = dark ? Colors.white : const Color(0xFF10201E);
    return SizedBox(
      width: 146,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: Colors.white.withValues(alpha: dark ? 0.18 : 0.85),
            width: 1,
          ),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [baseTop, baseBottom],
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(19),
          child: Stack(
            fit: StackFit.expand,
            children: [
              // 专辑主色的柔光色块：用径向渐变模拟模糊，避免逐卡 BackdropFilter
              // 在横向滑动时重复采样背景导致掉帧。
              Positioned(
                top: -26,
                right: -22,
                child: IgnorePointer(
                  child: Container(
                    width: 110,
                    height: 110,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: [
                          tint.withValues(alpha: dark ? 0.55 : 0.50),
                          tint.withValues(alpha: 0),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                bottom: -30,
                left: -24,
                child: IgnorePointer(
                  child: Container(
                    width: 120,
                    height: 120,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: [
                          tint.withValues(alpha: dark ? 0.34 : 0.28),
                          tint.withValues(alpha: 0),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Material(
                color: Colors.transparent,
                child: Column(
                  children: [
                    Expanded(
                      child: InkWell(
                        onTap: widget.onPlay,
                        child: SizedBox.expand(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                SongCover(url: widget.song.coverUrl, size: 68),
                                const SizedBox(height: 6),
                                Text(
                                  widget.song.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    color: titleColor,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  widget.song.artistNames,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    SongRowLikeButton(song: widget.song),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 场景歌曲行：背景按专辑封面主色做渐变与柔光晕染（与推荐卡片同一套取色逻辑），
/// 歌曲本身仍复用 [SongRow] 的布局与交互。
class _AlbumTintedSongRow extends StatefulWidget {
  const _AlbumTintedSongRow({
    super.key,
    required this.song,
    required this.index,
    required this.onTap,
  });

  final Song song;
  final int index;
  final VoidCallback onTap;

  @override
  State<_AlbumTintedSongRow> createState() => _AlbumTintedSongRowState();
}

class _AlbumTintedSongRowState extends State<_AlbumTintedSongRow> {
  late Color _tint;

  @override
  void initState() {
    super.initState();
    _tint = _fallbackTint(widget.song);
    _loadAlbumColor();
  }

  @override
  void didUpdateWidget(covariant _AlbumTintedSongRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.song.id != widget.song.id ||
        oldWidget.song.platform != widget.song.platform ||
        oldWidget.song.coverUrl != widget.song.coverUrl) {
      _tint = _fallbackTint(widget.song);
      _loadAlbumColor();
    }
  }

  Color _fallbackTint(Song song) {
    return AlbumPalette.fallbackColor(
      '${song.id}|${song.name}|${song.platform.name}',
    );
  }

  Future<void> _loadAlbumColor() async {
    final song = widget.song;
    final color = await AlbumPalette.colorFor(song.coverUrl);
    if (!mounted || color == null) return;
    if (widget.song.id != song.id || widget.song.platform != song.platform) {
      return;
    }
    setState(() => _tint = color);
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final tint = _tint;
    final baseTop = Color.alphaBlend(
      tint.withValues(alpha: dark ? 0.34 : 0.26),
      dark ? const Color(0xCC16242C) : const Color(0xD9FFFFFF),
    );
    final baseBottom = Color.alphaBlend(
      tint.withValues(alpha: dark ? 0.16 : 0.10),
      dark ? const Color(0xCC101C24) : const Color(0xD9FFFFFF),
    );
    // 每行独立成层：专辑取色异步返回时只重绘这一行，滚动时直接复用缓存图层。
    return RepaintBoundary(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Stack(
            children: [
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                      colors: [baseTop, baseBottom],
                    ),
                  ),
                ),
              ),
              Positioned(
                top: -34,
                right: -24,
                child: IgnorePointer(
                  child: Container(
                    width: 130,
                    height: 130,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: [
                          tint.withValues(alpha: dark ? 0.50 : 0.42),
                          tint.withValues(alpha: 0),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                bottom: -40,
                left: -30,
                child: IgnorePointer(
                  child: Container(
                    width: 130,
                    height: 130,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: [
                          tint.withValues(alpha: dark ? 0.28 : 0.22),
                          tint.withValues(alpha: 0),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              SongRow(
                song: widget.song,
                index: widget.index,
                showLikeButton: true,
                onTap: widget.onTap,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
