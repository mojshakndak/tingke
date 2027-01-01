import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tingke/features/auth/presentation/providers/auth_provider.dart';
import 'package:tingke/features/discovery/domain/listening_scene.dart';
import 'package:tingke/features/discovery/presentation/pages/scene_songs_page.dart'
    show loadSceneSongs;
import 'package:tingke/features/player/presentation/providers/player_provider.dart';
import 'package:tingke/core/source_priority/source_priority.dart';
import 'package:tingke/models/platform_type.dart';
import 'package:tingke/models/playlist.dart';
import 'package:tingke/models/song.dart';

import '../l10n/tingke_strings.dart';
import 'playlist_recommendations.dart';
import 'scene_pick_history.dart';

/// 场景选歌状态：放在根 ProviderScope 里，切换底部 Tab 后仍然保留列表。
@immutable
class TingkeSceneState {
  final String? selectedSceneId;
  final String label;
  final bool loading;
  final String? error;
  final List<Song> songs;

  /// 当前场景的歌单推荐（来自推荐源顺位第一位的已登录源）。
  final List<Playlist> playlists;

  /// 场景歌单实际来源平台（用于「来自 X」标注）。
  final PlatformType? playlistSource;

  const TingkeSceneState({
    this.selectedSceneId,
    this.label = '',
    this.loading = false,
    this.error,
    this.songs = const <Song>[],
    this.playlists = const <Playlist>[],
    this.playlistSource,
  });

  TingkeSceneState copyWith({
    String? selectedSceneId,
    String? label,
    bool? loading,
    String? error,
    bool clearError = false,
    List<Song>? songs,
    List<Playlist>? playlists,
    PlatformType? playlistSource,
  }) {
    return TingkeSceneState(
      selectedSceneId: selectedSceneId ?? this.selectedSceneId,
      label: label ?? this.label,
      loading: loading ?? this.loading,
      error: clearError ? null : (error ?? this.error),
      songs: songs ?? this.songs,
      playlists: playlists ?? this.playlists,
      playlistSource: playlistSource ?? this.playlistSource,
    );
  }
}

class TingkeSceneController extends StateNotifier<TingkeSceneState> {
  TingkeSceneController(
    this._ref, {
    this.history = const ScenePickHistory(),
    math.Random? random,
  }) : _random = random ?? math.Random(),
       super(const TingkeSceneState());

  final Ref _ref;

  /// 每个场景最近选过哪些歌（Hive 持久化），用于下次避开上一批。
  final ScenePickHistory history;
  final math.Random _random;

  /// 每个场景最近展示过的歌单键，下次点同一场景优先换一批。
  final Map<String, List<String>> _recentPlaylists = <String, List<String>>{};
  static const int _recentPlaylistLimit = 60;

  /// 播放某个场景；返回需要提示给用户的文案（没有则返回 null）。
  Future<String?> play(ListeningScene scene, {required String label}) async {
    if (state.loading) return null;
    final auth = _ref.read(authProvider);
    if (!PlatformType.musicServices.any(auth.isLoggedIn)) {
      return Tk.loginRequired;
    }
    state = state.copyWith(
      selectedSceneId: scene.id,
      label: label,
      loading: true,
      clearError: true,
    );
    try {
      // 每个场景单独记历史：上次选过的歌这次不再出现；页码逐次轮换
      // （1 → 2 → 3 → 1），避免永远只拿每个关键词的第一页。
      final snapshot = history.snapshot(scene.id);
      final page = sceneSearchPageFor(snapshot.picks);
      // 场景歌单：按推荐源顺位找第一位可用源，用场景关键词轮换搜索（与歌曲
      // 并行请求，不增加等待时间）。
      final keywords = scene.keywords;
      final keyword = keywords[snapshot.picks % keywords.length];
      final playlistPage = 1 + ((snapshot.picks ~/ keywords.length) % 3);
      final playlistsFuture = loadRecommendedPlaylists(
        order: _ref.read(sourcePriorityProvider).recommendationOrder,
        keyword: keyword,
        page: playlistPage,
        limit: 12,
        excludeKeys: _recentPlaylists[scene.id] ?? const <String>[],
        random: _random,
      );
      var result = await loadSceneSongs(
        scene,
        avoidKeys: snapshot.recentKeys,
        page: page,
        random: _random,
      );
      if (!mounted) return null;
      if (page > 1 && result.songs.length < 10) {
        // 翻页后候选太少（有些关键词没有第 2/3 页结果）：退回第一页再取。
        result = await loadSceneSongs(
          scene,
          avoidKeys: snapshot.recentKeys,
          page: 1,
          random: _random,
        );
        if (!mounted) return null;
      }
      final playlistResult = await playlistsFuture;
      if (!mounted) return null;
      final playlists = _rememberScenePlaylists(
        scene.id,
        playlistResult.playlists,
      );
      if (!result.hasSongs) {
        final reason = result.errorsByPlatform.values.isNotEmpty
            ? result.errorsByPlatform.values.first
            : (result.anyPlatformLoggedIn ? Tk.sceneEmpty : Tk.loginRequired);
        state = state.copyWith(
          loading: false,
          songs: const <Song>[],
          playlists: playlists,
          playlistSource: playlistResult.platform,
          error: reason,
        );
        return null;
      }
      state = state.copyWith(
        loading: false,
        songs: result.songs,
        playlists: playlists,
        playlistSource: playlistResult.platform,
        clearError: true,
      );
      // 记住这一次选出的歌，下一次同一场景优先避开它们。
      unawaited(
        history.record(scene.id, result.songs.map((song) => song.dedupeKey)),
      );
      unawaited(_ref.read(playerProvider.notifier).playShuffled(result.songs));
      return Tk.scenePlaying(label, result.songs.length);
    } catch (_) {
      if (!mounted) return null;
      state = state.copyWith(
        loading: false,
        error: Tk.sceneFailed,
        playlists: const <Playlist>[],
      );
      return null;
    }
  }

  List<Playlist> _rememberScenePlaylists(
    String sceneId,
    List<Playlist> playlists,
  ) {
    if (playlists.isEmpty) return const <Playlist>[];
    final keys = [
      for (final playlist in playlists)
        '${playlist.platform.name}:${playlist.id}',
    ];
    _recentPlaylists[sceneId] = <String>{
      ...keys,
      ...(_recentPlaylists[sceneId] ?? const <String>[]),
    }.take(_recentPlaylistLimit).toList(growable: false);
    return playlists;
  }
}

final tingkeSceneProvider =
    StateNotifierProvider<TingkeSceneController, TingkeSceneState>(
      (ref) => TingkeSceneController(ref),
    );
