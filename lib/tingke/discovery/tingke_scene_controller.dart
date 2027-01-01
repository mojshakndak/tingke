import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tingke/features/auth/presentation/providers/auth_provider.dart';
import 'package:tingke/features/discovery/domain/listening_scene.dart';
import 'package:tingke/features/discovery/presentation/pages/scene_songs_page.dart'
    show loadSceneSongs;
import 'package:tingke/features/player/presentation/providers/player_provider.dart';
import 'package:tingke/models/platform_type.dart';
import 'package:tingke/models/song.dart';

import '../l10n/tingke_strings.dart';
import 'scene_pick_history.dart';

/// 场景选歌状态：放在根 ProviderScope 里，切换底部 Tab 后仍然保留列表。
@immutable
class TingkeSceneState {
  final String? selectedSceneId;
  final String label;
  final bool loading;
  final String? error;
  final List<Song> songs;

  const TingkeSceneState({
    this.selectedSceneId,
    this.label = '',
    this.loading = false,
    this.error,
    this.songs = const <Song>[],
  });

  TingkeSceneState copyWith({
    String? selectedSceneId,
    String? label,
    bool? loading,
    String? error,
    bool clearError = false,
    List<Song>? songs,
  }) {
    return TingkeSceneState(
      selectedSceneId: selectedSceneId ?? this.selectedSceneId,
      label: label ?? this.label,
      loading: loading ?? this.loading,
      error: clearError ? null : (error ?? this.error),
      songs: songs ?? this.songs,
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
      if (!result.hasSongs) {
        final reason = result.errorsByPlatform.values.isNotEmpty
            ? result.errorsByPlatform.values.first
            : (result.anyPlatformLoggedIn ? Tk.sceneEmpty : Tk.loginRequired);
        state = state.copyWith(
          loading: false,
          songs: const <Song>[],
          error: reason,
        );
        return null;
      }
      state = state.copyWith(
        loading: false,
        songs: result.songs,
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
      state = state.copyWith(loading: false, error: Tk.sceneFailed);
      return null;
    }
  }
}

final tingkeSceneProvider =
    StateNotifierProvider<TingkeSceneController, TingkeSceneState>(
      (ref) => TingkeSceneController(ref),
    );
