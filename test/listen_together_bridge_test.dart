import 'package:flutter_test/flutter_test.dart';
import 'package:tingke/features/listen_together/application/playback_bridge.dart';
import 'package:tingke/features/listen_together/domain/room_models.dart';
import 'package:tingke/features/player/presentation/providers/player_provider.dart';

import 'listen_together_test_support.dart';

void main() {
  late DateTime now;
  late FakePlaybackActions actions;
  late List<TogetherControlRequest> emitted;
  late PlaybackBridge bridge;

  setUp(() {
    now = DateTime(2026, 12, 29, 20, 0, 0);
    actions = FakePlaybackActions();
    emitted = <TogetherControlRequest>[];
    bridge = PlaybackBridge(
      actions: actions,
      onLocalControl: emitted.add,
      now: () => now,
    );
  });

  void advance(int ms) {
    now = now.add(Duration(milliseconds: ms));
  }

  test('本地切歌上报 playSong 并携带歌曲与播放状态', () {
    final song1 = testSong('s1', '第一首');
    actions.setState(
      const PlayerState().copyWith(
        currentSong: song1,
        isPlaying: true,
        position: Duration.zero,
      ),
    );
    bridge.resetBaseline(actions.state);

    final song2 = testSong('s2', '第二首');
    actions.setState(
      actions.state.copyWith(
        currentSong: song2,
        isPlaying: true,
        position: Duration.zero,
      ),
    );
    advance(200);
    bridge.onPlayerState(actions.state);

    expect(emitted, hasLength(1));
    expect(emitted.single.op, TogetherControlOp.playSong);
    expect(emitted.single.song?.id, 's2');
    expect(emitted.single.playing, isTrue);
    expect(emitted.single.positionMs, 0);
  });

  test('本地暂停与继续播放分别上报 pause / play', () {
    final song = testSong('s1', '第一首');
    actions.setState(
      const PlayerState().copyWith(
        currentSong: song,
        isPlaying: true,
        position: const Duration(seconds: 10),
      ),
    );
    bridge.resetBaseline(actions.state);

    advance(1000);
    actions.setState(
      actions.state.copyWith(
        isPlaying: false,
        position: const Duration(seconds: 11),
      ),
    );
    bridge.onPlayerState(actions.state);
    expect(emitted, hasLength(1));
    expect(emitted.last.op, TogetherControlOp.pause);
    expect(emitted.last.positionMs, 11000);

    advance(500);
    actions.setState(
      actions.state.copyWith(
        isPlaying: true,
        position: const Duration(seconds: 11),
      ),
    );
    bridge.onPlayerState(actions.state);
    expect(emitted, hasLength(2));
    expect(emitted.last.op, TogetherControlOp.play);
  });

  test('本地进度跳变超过阈值才上报 seek', () {
    final song = testSong('s1', '第一首');
    actions.setState(
      const PlayerState().copyWith(
        currentSong: song,
        isPlaying: true,
        position: const Duration(seconds: 10),
      ),
    );
    bridge.resetBaseline(actions.state);

    // 正常推进 1 秒：不上报。
    advance(1000);
    actions.setState(
      actions.state.copyWith(position: const Duration(seconds: 11)),
    );
    bridge.onPlayerState(actions.state);
    expect(emitted, isEmpty);

    // 拖到 40 秒：上报 seek。
    advance(500);
    actions.setState(
      actions.state.copyWith(position: const Duration(seconds: 40)),
    );
    bridge.onPlayerState(actions.state);
    expect(emitted, hasLength(1));
    expect(emitted.single.op, TogetherControlOp.seek);
    expect(emitted.single.positionMs, 40000);
  });

  test('应用远端状态后静默窗口内不产生本地回环', () async {
    final song1 = testSong('s1', '第一首');
    actions.setState(
      const PlayerState().copyWith(
        currentSong: song1,
        isPlaying: true,
        position: const Duration(seconds: 5),
      ),
    );
    bridge.resetBaseline(actions.state);

    final song2 = testSong('s2', '第二首');
    final playback = RoomPlaybackState(
      version: 2,
      song: SongRef.fromSong(song2),
      playing: true,
      positionMs: 30000,
      updatedAtMs: now.millisecondsSinceEpoch,
      actor: '房主',
    );
    await bridge.applyRemote(playback, clockOffsetMs: 0);
    expect(emitted, isEmpty);
    expect(actions.calls, contains('playSong:s2'));
    expect(actions.calls, contains('seek:30000'));

    // 静默窗口内播放器回调不应被当成本地操作。
    bridge.onPlayerState(actions.state);
    advance(300);
    bridge.onPlayerState(actions.state);
    expect(emitted, isEmpty);

    // 窗口结束后正常推进也不应误报 seek。
    advance(1500);
    bridge.onPlayerState(
      actions.state.copyWith(position: const Duration(seconds: 31)),
    );
    expect(emitted, isEmpty);
  });

  test('同曲远端状态仅在大偏差时 seek，并同步播放/暂停', () async {
    final song = testSong('s1', '第一首');
    actions.setState(
      const PlayerState().copyWith(
        currentSong: song,
        isPlaying: true,
        position: const Duration(seconds: 10),
      ),
    );
    bridge.resetBaseline(actions.state);

    // 偏差 500ms：不 seek。
    await bridge.applyRemote(
      RoomPlaybackState(
        version: 2,
        song: SongRef.fromSong(song),
        playing: true,
        positionMs: 10500,
        updatedAtMs: now.millisecondsSinceEpoch,
      ),
      clockOffsetMs: 0,
    );
    expect(actions.calls.where((call) => call.startsWith('seek')), isEmpty);

    // 暂停且偏差较大：pause + seek。
    advance(1000);
    await bridge.applyRemote(
      RoomPlaybackState(
        version: 3,
        song: SongRef.fromSong(song),
        playing: false,
        positionMs: 60000,
        updatedAtMs: now.millisecondsSinceEpoch,
      ),
      clockOffsetMs: 0,
    );
    expect(actions.calls, contains('pause'));
    expect(actions.calls, contains('seek:60000'));
    expect(actions.state.isPlaying, isFalse);
  });

  test('远端为空歌单时暂停本地播放', () async {
    final song = testSong('s1', '第一首');
    actions.setState(
      const PlayerState().copyWith(currentSong: song, isPlaying: true),
    );
    bridge.resetBaseline(actions.state);

    await bridge.applyRemote(
      const RoomPlaybackState(version: 2, playing: false),
      clockOffsetMs: 0,
    );
    expect(actions.calls, contains('pause'));
    expect(actions.state.isPlaying, isFalse);
    expect(emitted, isEmpty);
  });
}
