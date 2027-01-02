import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:tingke/features/listen_together/application/room_controller.dart';
import 'package:tingke/features/listen_together/application/together_state.dart';
import 'package:tingke/features/listen_together/data/identity_store.dart';
import 'package:tingke/features/listen_together/data/relay_audio_source.dart';
import 'package:tingke/features/listen_together/data/room_discovery.dart';
import 'package:tingke/features/listen_together/data/room_host_server.dart';
import 'package:tingke/features/listen_together/data/session_store.dart';
import 'package:tingke/features/listen_together/data/shared_playback_file_store.dart';
import 'package:tingke/features/listen_together/domain/room_models.dart';
import 'package:tingke/models/platform_type.dart';
import 'package:tingke/models/song.dart';
import 'package:tingke/tingke/l10n/tingke_strings.dart';

import 'listen_together_test_support.dart';

const int _discoveryPort = 47961;
const int _servicePort = 47962;

/// 模拟真实播放器：本机取流失败（且没有收到的本地副本）时进入错误状态，
/// 收到对方传来的文件后由 [sharedFiles] 命中本地副本即可正常播放。
class _FailableActions extends FakePlaybackActions {
  _FailableActions({required this.sharedFiles});

  final SharedPlaybackFileStore sharedFiles;
  final Set<String> failing = <String>{};

  bool _canPlay(Song song) {
    if (!failing.contains(song.id)) return true;
    final platform = song.platform.name;
    return sharedFiles.pathForRef(platform, song.id) != null;
  }

  @override
  Future<void> playSong(Song song) async {
    if (_canPlay(song)) {
      await super.playSong(song);
      // 与真实播放器一致：成功起播会清掉上一次的播放错误。
      state = state.copyWith(error: () => null);
      return;
    }
    calls.add('playSongFailed:${song.id}');
    state = state.copyWith(
      currentSong: song,
      isPlaying: false,
      position: Duration.zero,
      error: () => 'unavailable',
    );
  }

  @override
  Future<void> play() async {
    if (state.error != null && !state.isPlaying) {
      calls.add('playBlocked');
      return;
    }
    await super.play();
  }
}

class _FakeRelaySource implements RelayAudioSource {
  final Map<String, List<int>> files = <String, List<int>>{};

  void put(String platform, String id, List<int> bytes) {
    files['$platform:$id'] = bytes;
  }

  @override
  Future<RelayAudioStream?> open(SongRef song) async {
    final data = files['${song.platform}:${song.id}'];
    if (data == null) return null;
    const chunkSize = 1024;
    final chunks = <List<int>>[];
    for (var i = 0; i < data.length; i += chunkSize) {
      chunks.add(data.sublist(i, min(i + chunkSize, data.length)));
    }
    return RelayAudioStream(
      bytes: Stream<List<int>>.fromIterable(chunks),
      totalBytes: data.length,
    );
  }
}

Future<void> _pumpUntil(
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 8),
  String? reason,
}) => waitFor(condition, timeout: timeout, reason: reason);

void main() {
  test('成员无法播放时房主传歌；房主无法播放时成员传歌（双向互传）', () async {
    final hostTemp = Directory.systemTemp.createTempSync('tingke_relay_host_');
    final guestTemp = Directory.systemTemp.createTempSync(
      'tingke_relay_guest_',
    );
    final hostShared = SharedPlaybackFileStore();
    final guestShared = SharedPlaybackFileStore();
    final hostActions = _FailableActions(sharedFiles: hostShared);
    final guestActions = _FailableActions(sharedFiles: guestShared);
    final hostSource = _FakeRelaySource();
    final guestSource = _FakeRelaySource();
    final hostStore = InMemoryTogetherSessionStore();
    final guestStore = InMemoryTogetherSessionStore();

    // 房主能放 k1（提供给成员），不能放 k2（由成员提供）。
    hostActions.failing.add('k2');
    final k1Bytes = List<int>.generate(5000, (index) => index % 251);
    final k2Bytes = List<int>.generate(3700, (index) => (index * 7) % 253);
    hostSource.put('kugou', 'k1', k1Bytes);
    guestSource.put('netease', 'k2', k2Bytes);
    // 成员不能放 k1，能放 k2。
    guestActions.failing.add('k1');

    final host = TogetherController(
      actions: hostActions,
      sessionStore: hostStore,
      identityStore: InMemoryTogetherIdentityStore(clientId: 'host-t'),
      sharedFiles: hostShared,
      relaySource: hostSource,
      relayTempDir: () async => hostTemp.path,
      codeGenerator: () => '8642',
      discoveryPort: _discoveryPort,
      servicePort: _servicePort,
    );
    final guest = TogetherController(
      actions: guestActions,
      sessionStore: guestStore,
      identityStore: InMemoryTogetherIdentityStore(clientId: 'guest-t'),
      sharedFiles: guestShared,
      relaySource: guestSource,
      relayTempDir: () async => guestTemp.path,
      discoveryPort: _discoveryPort,
      connector: RoomConnector(
        finder: RoomFinder(discoveryPort: _discoveryPort),
      ),
    );
    addTearDown(() async {
      await host.leaveRoom();
      await guest.leaveRoom();
      host.dispose();
      guest.dispose();
    });

    await host.hostRoom('房主');
    await guest.joinRoom(code: '8642', nickname: '成员');
    expect(host.state.phase, TogetherPhase.hosting);
    expect(guest.state.phase, TogetherPhase.connected);
    await _pumpUntil(() => host.state.hasPeer);
    expect(hostActions.roomPlaybackMode, isTrue);
    expect(guestActions.roomPlaybackMode, isTrue);

    // —— 方向一：房主点 k1，成员无法播放 → 请求房主传歌 ——
    final k1 = testSong('k1', '房主有的歌');
    hostActions.setState(
      hostActions.state.copyWith(
        currentSong: k1,
        isPlaying: true,
        position: Duration.zero,
      ),
    );
    host.onPlayerState(hostActions.state);

    await _pumpUntil(
      () => guest.state.playback.song?.id == 'k1',
      reason: '成员应收到房间播放状态',
    );
    await _pumpUntil(
      () => guestShared.pathForRef('kugou', 'k1') != null,
      reason: '成员应收到房主传来的音频文件',
    );
    final guestPath = guestShared.pathForRef('kugou', 'k1')!;
    final guestFile = File(guestPath);
    expect(guestFile.existsSync(), isTrue);
    expect(guestFile.readAsBytesSync(), k1Bytes);
    await _pumpUntil(
      () =>
          guestActions.state.isPlaying &&
          guestActions.state.currentSong?.id == 'k1' &&
          guestActions.state.error == null,
      reason: '成员收到本地副本后应开始播放',
    );
    await _pumpUntil(() => guest.state.transfer == null);
    expect(
      guest.state.messages.any(
        (message) => message.isSystem && message.text.contains('已收到'),
      ),
      isTrue,
    );

    // —— 方向二：成员点 k2，房主无法播放 → 请求成员传歌 ——
    // 等远端应用后的静默窗口结束，再模拟成员本地点歌。
    await Future<void>.delayed(const Duration(milliseconds: 1000));
    final k2 = testSong('k2', '成员有的歌', platform: PlatformType.netease);
    guestActions.setState(
      guestActions.state.copyWith(
        currentSong: k2,
        isPlaying: true,
        position: Duration.zero,
      ),
    );
    guest.onPlayerState(guestActions.state);

    await _pumpUntil(
      () => host.state.playback.song?.id == 'k2',
      reason: '房主应执行成员的点歌请求',
    );
    await _pumpUntil(
      () => hostShared.pathForRef('netease', 'k2') != null,
      reason: '房主应收到成员传来的音频文件',
    );
    final hostPath = hostShared.pathForRef('netease', 'k2')!;
    expect(File(hostPath).readAsBytesSync(), k2Bytes);
    await _pumpUntil(
      () =>
          hostActions.state.isPlaying &&
          hostActions.state.currentSong?.id == 'k2' &&
          hostActions.state.error == null,
      reason: '房主收到本地副本后应开始播放',
    );
    await _pumpUntil(() => host.state.transfer == null);

    // 离开后本地副本与映射被清理。
    await guest.leaveRoom();
    expect(guestShared.pathForRef('kugou', 'k1'), isNull);
    expect(guestActions.roomPlaybackMode, isFalse);
    await host.leaveRoom();
    expect(hostShared.pathForRef('netease', 'k2'), isNull);
    expect(hostActions.roomPlaybackMode, isFalse);
  });

  test('双方都无法取流时告知对方无法播放并结束等待', () async {
    final hostTemp = Directory.systemTemp.createTempSync('tingke_relay_host2_');
    final guestTemp = Directory.systemTemp.createTempSync(
      'tingke_relay_guest2_',
    );
    final hostShared = SharedPlaybackFileStore();
    final guestShared = SharedPlaybackFileStore();
    final hostActions = _FailableActions(sharedFiles: hostShared);
    final guestActions = _FailableActions(sharedFiles: guestShared);
    hostActions.failing.add('k3');
    guestActions.failing.add('k3');

    final host = TogetherController(
      actions: hostActions,
      sessionStore: InMemoryTogetherSessionStore(),
      identityStore: InMemoryTogetherIdentityStore(clientId: 'host-u'),
      sharedFiles: hostShared,
      relaySource: _FakeRelaySource(),
      relayTempDir: () async => hostTemp.path,
      codeGenerator: () => '9753',
      discoveryPort: _discoveryPort + 2,
      servicePort: _servicePort + 2,
    );
    final guest = TogetherController(
      actions: guestActions,
      sessionStore: InMemoryTogetherSessionStore(),
      identityStore: InMemoryTogetherIdentityStore(clientId: 'guest-u'),
      sharedFiles: guestShared,
      relaySource: _FakeRelaySource(),
      relayTempDir: () async => guestTemp.path,
      discoveryPort: _discoveryPort + 2,
      connector: RoomConnector(
        finder: RoomFinder(
          discoveryPort: _discoveryPort + 2,
          attempts: 2,
          attemptInterval: const Duration(milliseconds: 100),
        ),
      ),
    );
    addTearDown(() async {
      await host.leaveRoom();
      await guest.leaveRoom();
      host.dispose();
      guest.dispose();
    });

    await host.hostRoom('房主');
    await guest.joinRoom(code: '9753', nickname: '成员');
    await _pumpUntil(() => host.state.hasPeer);

    final k3 = testSong('k3', '都放不了');
    hostActions.setState(
      hostActions.state.copyWith(
        currentSong: k3,
        isPlaying: true,
        position: Duration.zero,
      ),
    );
    host.onPlayerState(hostActions.state);

    await _pumpUntil(() => guest.state.playback.song?.id == 'k3');
    await _pumpUntil(
      () => guest.state.messages.any(
        (message) =>
            message.isSystem &&
            message.text == Tk.togetherTransferUnavailable('都放不了'),
      ),
      reason: '房主无法提供歌曲时应回复不可用',
    );
    await _pumpUntil(() => guest.state.transfer == null);
    expect(guestShared.pathForRef('kugou', 'k3'), isNull);
    // 房间模式下播放失败不会自动跳歌。
    expect(hostActions.roomPlaybackMode, isTrue);
  });
  test('离结束 10 秒时提前预取下一首，切歌时直接用本地副本起播', () async {
    final hostTemp = Directory.systemTemp.createTempSync(
      'tingke_prefetch_host_',
    );
    final guestTemp = Directory.systemTemp.createTempSync(
      'tingke_prefetch_guest_',
    );
    final hostShared = SharedPlaybackFileStore();
    final guestShared = SharedPlaybackFileStore();
    final hostActions = _FailableActions(sharedFiles: hostShared);
    final guestActions = _FailableActions(sharedFiles: guestShared);
    final hostSource = _FakeRelaySource();

    final current = testSong('p1', '当前曲');
    final next = testSong('p9', '下一首');
    final nextBytes = List<int>.generate(4200, (index) => (index * 3) % 251);
    hostSource.put('kugou', 'p9', nextBytes);
    // 成员本来放不了下一首：只有预取到的本地副本能让它起播。
    guestActions.failing.add('p9');

    final host = TogetherController(
      actions: hostActions,
      sessionStore: InMemoryTogetherSessionStore(),
      identityStore: InMemoryTogetherIdentityStore(clientId: 'host-p'),
      sharedFiles: hostShared,
      relaySource: hostSource,
      relayTempDir: () async => hostTemp.path,
      codeGenerator: () => '8643',
      discoveryPort: 47971,
      servicePort: 47972,
    );
    final guest = TogetherController(
      actions: guestActions,
      sessionStore: InMemoryTogetherSessionStore(),
      identityStore: InMemoryTogetherIdentityStore(clientId: 'guest-p'),
      sharedFiles: guestShared,
      relaySource: _FakeRelaySource(),
      relayTempDir: () async => guestTemp.path,
      discoveryPort: 47971,
      connector: RoomConnector(finder: RoomFinder(discoveryPort: 47971)),
    );
    addTearDown(() async {
      await host.leaveRoom();
      await guest.leaveRoom();
      host.dispose();
      guest.dispose();
    });

    await host.hostRoom('房主');
    await guest.joinRoom(code: '8643', nickname: '成员');
    await _pumpUntil(() => host.state.hasPeer);

    // 房主：当前 p1、下一首 p9、播到 2:55 / 3:00（离结束 5 秒）。
    hostActions.setState(
      hostActions.state.copyWith(
        currentSong: current,
        playlist: <Song>[current, next],
        currentIndex: 0,
        isPlaying: true,
        position: const Duration(minutes: 2, seconds: 55),
        duration: const Duration(minutes: 3),
      ),
    );
    host.onPlayerState(hostActions.state);

    await _pumpUntil(
      () => guest.state.playback.song?.id == 'p1',
      reason: '成员应收到当前播放状态',
    );
    await _pumpUntil(
      () => guest.state.playback.nextSong?.id == 'p9',
      reason: '房间状态应带上下一首（nextSong）',
    );

    await _pumpUntil(
      () => guestShared.pathForRef('kugou', 'p9') != null,
      timeout: const Duration(seconds: 12),
      reason: '快结束时成员应提前拿到下一首的音频',
    );
    expect(
      File(guestShared.pathForRef('kugou', 'p9')!).readAsBytesSync(),
      nextBytes,
    );
    // 预取不切歌：当前曲仍然是 p1。
    expect(guest.state.playback.song?.id, 'p1');
    expect(guest.state.transfer, isNull);

    // 房主切到 p9：成员本地副本已就绪，直接起播（不需要再等传输）。
    hostActions.setState(
      hostActions.state.copyWith(
        currentSong: next,
        currentIndex: 1,
        isPlaying: true,
        position: Duration.zero,
      ),
    );
    host.onPlayerState(hostActions.state);
    await _pumpUntil(
      () =>
          guestActions.state.currentSong?.id == 'p9' &&
          guestActions.state.isPlaying &&
          guestActions.state.error == null,
      reason: '切歌后成员应直接用预取的本地副本起播',
    );
  });
}
