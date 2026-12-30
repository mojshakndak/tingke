import 'dart:async';

import 'package:tingke/features/player/presentation/providers/player_provider.dart';
import 'package:tingke/models/song.dart';

import '../domain/room_models.dart';

/// 一起听对播放器的最小操作集合；生产环境由 [PlayerNotifier] 适配，
/// 测试里可以注入假实现。
abstract class PlaybackActions {
  Future<PlayerState> readState();

  Future<void> playSong(Song song);

  Future<void> seek(Duration position);

  Future<void> play();

  Future<void> pause();

  Future<void> skipToNext();

  Future<void> skipToPrevious();

  /// 一起听房间期间切换播放器的失败策略（默认不处理，由生产适配器覆盖）。
  Future<void> setRoomPlaybackMode(bool enabled) async {}
}

/// 把本地播放器变化翻译成房间控制请求，并把远端房间状态应用到本地播放器。
///
/// 关键约束：
/// * 只有用户/本地操作才上报，远端应用产生的状态变化通过抑制窗口忽略，避免回环；
/// * 进度偏差超过 [seekToleranceMs] 才触发 seek，小偏差不打断播放。
class PlaybackBridge {
  PlaybackBridge({
    required this.actions,
    required this.onLocalControl,
    this.onRemotePlayFailed,
    DateTime Function()? now,
    this.seekToleranceMs = 2500,
  }) : _now = now ?? DateTime.now;

  final PlaybackActions actions;
  final void Function(TogetherControlRequest request) onLocalControl;

  /// 应用远端歌曲失败（本机无法播放）时回调，用于向对方请求传歌。
  final void Function(SongRef song)? onRemotePlayFailed;
  final DateTime Function() _now;

  /// 判定为“用户跳转进度”的偏差阈值（毫秒）。
  final int seekToleranceMs;

  /// 应用远端状态后的静默窗口，避免播放器异步回调被当成本地操作。
  static const int remoteSuppressWindowMs = 900;

  SongRef? _lastSong;
  bool _lastPlaying = false;
  int _lastPositionMs = 0;
  int _lastAtMs = 0;
  bool _hasBaseline = false;
  bool _suppressed = false;
  int _suppressUntilMs = 0;
  int _manualSuppressDepth = 0;

  /// 供控制器在“房主执行成员请求”期间临时静默本地监听。
  void suppressFor(Duration duration) {
    _suppressUntilMs = _now().millisecondsSinceEpoch + duration.inMilliseconds;
  }

  /// 精确包围一段由远端触发、但同步等待其完成的本地操作
  /// （例如房主执行成员的切歌请求），期间不产生本地上报。
  void beginSuppress() {
    _manualSuppressDepth++;
  }

  void endSuppress() {
    if (_manualSuppressDepth > 0) _manualSuppressDepth--;
  }

  /// 以给定播放器状态重置基线（例如开始一起听、应用完远端状态之后）。
  void resetBaseline(PlayerState state) {
    _record(state, _now().millisecondsSinceEpoch);
  }

  /// 监听播放器每次状态变化；只在非抑制窗口内识别本地操作。
  void onPlayerState(PlayerState state) {
    final nowMs = _now().millisecondsSinceEpoch;
    final suppressed =
        _suppressed || _manualSuppressDepth > 0 || nowMs < _suppressUntilMs;
    final previousSong = _lastSong;
    final previousPlaying = _lastPlaying;
    final previousPositionMs = _lastPositionMs;
    final previousAtMs = _lastAtMs;
    final hadBaseline = _hasBaseline;

    final song = state.currentSong == null
        ? null
        : SongRef.fromSong(state.currentSong!);
    final playing = state.isPlaying;
    final positionMs = state.position.inMilliseconds;

    if (suppressed || !hadBaseline) {
      _record(state, nowMs);
      return;
    }

    final songChanged = !_sameTrack(previousSong, song);
    if (songChanged && song != null) {
      _record(state, nowMs);
      onLocalControl(
        TogetherControlRequest(
          op: TogetherControlOp.playSong,
          song: song,
          positionMs: positionMs,
          playing: playing,
        ),
      );
      return;
    }
    if (songChanged) {
      _record(state, nowMs);
      return;
    }

    if (playing != previousPlaying) {
      _record(state, nowMs);
      onLocalControl(
        TogetherControlRequest(
          op: playing ? TogetherControlOp.play : TogetherControlOp.pause,
          positionMs: positionMs,
        ),
      );
      return;
    }

    if (song != null) {
      final elapsed = previousPlaying ? nowMs - previousAtMs : 0;
      final expected = previousPositionMs + (elapsed > 0 ? elapsed : 0);
      if ((positionMs - expected).abs() > seekToleranceMs) {
        _record(state, nowMs);
        onLocalControl(
          TogetherControlRequest(
            op: TogetherControlOp.seek,
            positionMs: positionMs,
          ),
        );
        return;
      }
    }
    _record(state, nowMs);
  }

  /// 应用房主广播的播放状态；与本地一致时不打断播放。
  ///
  /// [forceReload] 为 true 时强制重新加载当前歌曲（例如刚收到对方传来的
  /// 本地副本，需要从网络取流切换为本地文件播放）。
  Future<void> applyRemote(
    RoomPlaybackState playback, {
    required int clockOffsetMs,
    bool forceReload = false,
  }) async {
    _suppressed = true;
    try {
      final nowMs = _now().millisecondsSinceEpoch;
      final expectedMs = playback.expectedPositionMs(
        localNowMs: nowMs,
        clockOffsetMs: clockOffsetMs,
      );
      final local = await actions.readState();
      final target = playback.song?.toSong();
      if (target == null) {
        if (local.isPlaying) await actions.pause();
        return;
      }
      final sameTrack =
          !forceReload &&
          local.currentSong != null &&
          local.currentSong!.id == target.id &&
          local.currentSong!.platform == target.platform;

      if (!sameTrack) {
        await actions.playSong(target);
        final afterLoad = await actions.readState();
        final loadFailed =
            afterLoad.error != null &&
            !afterLoad.isPlaying &&
            afterLoad.currentSong != null &&
            afterLoad.currentSong!.id == target.id &&
            afterLoad.currentSong!.platform == target.platform;
        if (loadFailed) {
          // 本机取流失败：保留错误状态，由 finally 触发“请求对方传歌”。
          return;
        }
        if (expectedMs > 0) {
          await actions.seek(Duration(milliseconds: expectedMs));
        }
        if (playback.playing) {
          await actions.play();
        } else {
          await actions.pause();
        }
        return;
      }

      final localPositionMs = local.position.inMilliseconds;
      final drift = (localPositionMs - expectedMs).abs();
      if (playback.playing != local.isPlaying) {
        if (playback.playing) {
          await actions.play();
        } else {
          await actions.pause();
        }
      }
      if (drift > seekToleranceMs) {
        await actions.seek(Duration(milliseconds: expectedMs));
      }
    } catch (_) {
      // 本机无法播放该歌曲时保持本地现状，等待房主下一次状态或用户操作。
    } finally {
      _suppressUntilMs = _now().millisecondsSinceEpoch + remoteSuppressWindowMs;
      _suppressed = false;
      try {
        final finalState = await actions.readState();
        _record(finalState, _now().millisecondsSinceEpoch);
        final songRef = playback.song;
        final current = finalState.currentSong;
        if (songRef != null &&
            finalState.error != null &&
            !finalState.isPlaying &&
            current != null &&
            current.id == songRef.id &&
            current.platform.name == songRef.platform) {
          onRemotePlayFailed?.call(songRef);
        }
      } catch (_) {
        // 读取失败时下次状态更新会重新建立基线。
      }
    }
  }

  void _record(PlayerState state, int nowMs) {
    _lastSong = state.currentSong == null
        ? null
        : SongRef.fromSong(state.currentSong!);
    _lastPlaying = state.isPlaying;
    _lastPositionMs = state.position.inMilliseconds;
    _lastAtMs = nowMs;
    _hasBaseline = true;
  }

  static bool _sameTrack(SongRef? a, SongRef? b) {
    if (a == null || b == null) return a == null && b == null;
    return a.sameTrack(b);
  }
}
