import 'dart:async';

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
  TingkeSceneController(this._ref) : super(const TingkeSceneState());

  final Ref _ref;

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
      final result = await loadSceneSongs(scene);
      if (!mounted) return null;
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
