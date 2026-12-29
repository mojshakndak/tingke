import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:tingke/core/theme/platform_accent.dart';
import 'package:tingke/core/widgets/song_cover.dart';
import 'package:tingke/core/widgets/song_row.dart';
import 'package:tingke/features/auth/presentation/providers/auth_provider.dart';
import 'package:tingke/features/discovery/domain/listening_scene.dart';
import 'package:tingke/features/discovery/presentation/pages/scene_songs_page.dart'
    show loadSceneSongs;
import 'package:tingke/features/player/presentation/providers/player_provider.dart';
import 'package:tingke/features/search/presentation/providers/aggregated_search_provider.dart';
import 'package:tingke/models/platform_type.dart';
import 'package:tingke/models/song.dart';
import 'package:tingke/platform/base/platform_registry.dart';

import '../l10n/tingke_strings.dart';
import 'l10n/recommendation_strings.dart';
import 'tingke_recommendations.dart';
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
      ),
    );

class TingkeDiscoverPage extends ConsumerStatefulWidget {
  const TingkeDiscoverPage({super.key});

  @override
  ConsumerState<TingkeDiscoverPage> createState() => _TingkeDiscoverPageState();
}

class _TingkeDiscoverPageState extends ConsumerState<TingkeDiscoverPage> {
  final _searchController = TextEditingController();
  String? _selectedSceneId;
  bool _sceneLoading = false;
  String? _sceneError;
  List<Song> _sceneSongs = const <Song>[];
  String _sceneLabel = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(
          ref.read(tingkeRecommendationsProvider.notifier).ensureLoaded(),
        );
      }
    });
  }

  Future<void> _refreshRecommendations() =>
      ref.read(tingkeRecommendationsProvider.notifier).refresh();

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
    if (_sceneLoading) return;
    if (!_anyLoggedIn(ref.read(authProvider))) {
      _showMessage(Tk.loginRequired);
      return;
    }
    final label = listeningSceneLabel(context, scene);
    setState(() {
      _selectedSceneId = scene.id;
      _sceneLoading = true;
      _sceneError = null;
      _sceneLabel = label;
    });
    try {
      final result = await loadSceneSongs(scene);
      if (!mounted) return;
      if (!result.hasSongs) {
        final reason = result.errorsByPlatform.values.isNotEmpty
            ? result.errorsByPlatform.values.first
            : (result.anyPlatformLoggedIn ? Tk.sceneEmpty : Tk.loginRequired);
        setState(() {
          _sceneLoading = false;
          _sceneSongs = const <Song>[];
          _sceneError = reason;
        });
        return;
      }
      setState(() {
        _sceneLoading = false;
        _sceneSongs = result.songs;
        _sceneError = null;
      });
      unawaited(ref.read(playerProvider.notifier).playShuffled(result.songs));
      _showMessage(Tk.scenePlaying(label, result.songs.length));
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _sceneLoading = false;
        _sceneError = Tk.sceneFailed;
      });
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
                  backgroundColor: PlatformAccent.neutralColorOf(
                    item,
                  ).withValues(alpha: 0.15),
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
    final auth = ref.watch(authProvider);
    final search = ref.watch(tingkeSearchProvider);
    final loggedIn = _anyLoggedIn(auth);
    final rec = ref.watch(tingkeRecommendationsProvider);

    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  Tk.navDiscover,
                  style: textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.4,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: cs.primaryContainer,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(
                  Icons.graphic_eq_rounded,
                  color: cs.onPrimaryContainer,
                  size: 28,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            key: const Key('tingke-search-field'),
            controller: _searchController,
            textInputAction: TextInputAction.search,
            onChanged: (value) {
              final query = ref.read(tingkeSearchProvider).query;
              if (query.isNotEmpty && query != value.trim()) {
                ref.read(tingkeSearchProvider.notifier).clear();
              }
            },
            onSubmitted: (_) => unawaited(_search()),
            decoration: InputDecoration(
              labelText: Tk.searchHint,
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
                          ref.read(tingkeSearchProvider.notifier).clear();
                          FocusScope.of(context).unfocus();
                        },
                        icon: const Icon(Icons.clear_rounded),
                      ),
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(20),
              ),
            ),
          ),
          const SizedBox(height: 16),
          if (search.query.isNotEmpty)
            _SearchResults(state: search, onRetry: _search)
          else ...[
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
              onRefresh: () => unawaited(_refreshRecommendations()),
            ),
            const SizedBox(height: 16),
            Card(
              margin: EdgeInsets.zero,
              color: cs.surfaceContainerLow,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.shuffle_rounded,
                          color: cs.primary,
                          size: 22,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            Tk.sceneTitle,
                            style: textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        if (_sceneLoading)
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
                          ChoiceChip(
                            key: ValueKey('tingke-scene-${scene.id}'),
                            avatar: Icon(scene.icon, size: 18),
                            label: Text(listeningSceneLabel(context, scene)),
                            selected: _selectedSceneId == scene.id,
                            onSelected: _sceneLoading
                                ? null
                                : (_) => unawaited(_playScene(scene)),
                          ),
                      ],
                    ),
                    if (_sceneLoading) ...[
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
                    if (_sceneError != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        _sceneError!,
                        style: textTheme.bodySmall?.copyWith(color: cs.error),
                      ),
                    ],
                    if (!_sceneLoading &&
                        _sceneError == null &&
                        _sceneSongs.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Text(
                        Tk.scenePlaying(_sceneLabel, _sceneSongs.length),
                        style: textTheme.bodyMedium?.copyWith(
                          color: cs.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        Tk.sceneQueueSummary(
                          math.min(_sceneSongs.length, 8),
                          _sceneSongs.length,
                        ),
                        style: textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 4),
                      for (var i = 0; i < _sceneSongs.length && i < 8; i++)
                        SongRow(
                          key: ValueKey(
                            'scene-song-${_sceneSongs[i].platform.name}-${_sceneSongs[i].id}',
                          ),
                          song: _sceneSongs[i],
                          index: i + 1,
                          showLikeButton: true,
                          onTap: () {
                            unawaited(
                              ref
                                  .read(playerProvider.notifier)
                                  .playShuffled(_sceneSongs),
                            );
                          },
                        ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(Tk.searchResults(state.query), style: theme.textTheme.titleMedium),
        const SizedBox(height: 12),
        if (state.isLoading)
          const LinearProgressIndicator()
        else if (state.error != null) ...[
          Text(state.error!, style: TextStyle(color: theme.colorScheme.error)),
          TextButton(onPressed: onRetry, child: const Text(Tk.retry)),
        ] else if (songs.isEmpty)
          const Text(Tk.searchEmpty)
        else ...[
          for (final (index, song) in songs.indexed)
            SongRow(
              key: ValueKey('search-song-${song.dedupeKey}'),
              song: song,
              showLikeButton: true,
              onTap: () => unawaited(
                ref
                    .read(playerProvider.notifier)
                    .playPlaylist(songs, startIndex: index),
              ),
            ),
          if (state.isLoadingMore)
            const LinearProgressIndicator()
          else if (state.hasMore)
            Center(
              child: OutlinedButton(
                onPressed: () => unawaited(
                  ref.read(tingkeSearchProvider.notifier).loadMore(),
                ),
                child: const Text(Tk.searchLoadMore),
              ),
            )
          else if (state.errorsByPlatform.isNotEmpty)
            const Text(Tk.searchMoreFailed),
        ],
      ],
    );
  }
}

class _LoginCard extends StatelessWidget {
  const _LoginCard({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      color: cs.primaryContainer.withValues(alpha: 0.55),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(Icons.link_rounded, color: cs.primary, size: 28),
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
                    icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                    label: const Text(Tk.loginChoose),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RecommendationCard extends ConsumerWidget {
  const _RecommendationCard({required this.state, required this.onRefresh});

  final TingkeRecommendationState state;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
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
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      color: cs.surfaceContainerLow,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 8, 6),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: cs.secondaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.auto_awesome_outlined,
                    color: cs.onSecondaryContainer,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    RecommendationStrings.title,
                    style: textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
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
            SizedBox(
              key: const Key('tingke-recommendation-carousel'),
              height: 128 + MediaQuery.textScalerOf(context).scale(48),
              child: ListView.separated(
                key: ValueKey(state.revision),
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: songs.length,
                separatorBuilder: (_, _) => const SizedBox(width: 10),
                itemBuilder: (context, index) => _RecommendedSongTile(
                  song: songs[index],
                  onPlay: () => unawaited(
                    ref
                        .read(playerProvider.notifier)
                        .playPlaylist(songs, startIndex: index),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),
          ],
        ],
      ),
    );
  }
}

class _RecommendedSongTile extends StatelessWidget {
  const _RecommendedSongTile({required this.song, required this.onPlay});

  final Song song;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      width: 146,
      child: Material(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            Expanded(
              child: InkWell(
                onTap: onPlay,
                child: SizedBox.expand(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        SongCover(url: song.coverUrl, size: 68),
                        const SizedBox(height: 6),
                        Text(
                          song.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall,
                        ),
                        Text(
                          song.artistNames,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            SongRowLikeButton(song: song),
          ],
        ),
      ),
    );
  }
}
