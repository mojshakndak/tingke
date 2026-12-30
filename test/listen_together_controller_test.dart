import 'package:flutter_test/flutter_test.dart';
import 'package:tingke/features/listen_together/application/room_controller.dart';
import 'package:tingke/features/listen_together/application/together_state.dart';
import 'package:tingke/features/listen_together/data/identity_store.dart';
import 'package:tingke/features/listen_together/data/room_discovery.dart';
import 'package:tingke/features/listen_together/data/room_host_server.dart';
import 'package:tingke/features/listen_together/data/session_store.dart';
import 'package:tingke/features/listen_together/data/shared_playback_file_store.dart';

import 'listen_together_test_support.dart';

const int _discoveryPort = 47931;
const int _servicePort = 47932;

void main() {
  test('房主与成员通过房间码发现、双向控播、聊天并保存记录', () async {
    final hostActions = FakePlaybackActions();
    final guestActions = FakePlaybackActions();
    final hostStore = InMemoryTogetherSessionStore();
    final guestStore = InMemoryTogetherSessionStore();
    final host = TogetherController(
      actions: hostActions,
      sessionStore: hostStore,
      sharedFiles: SharedPlaybackFileStore(),
      identityStore: InMemoryTogetherIdentityStore(clientId: 'host-client'),
      codeGenerator: () => '4321',
      discoveryPort: _discoveryPort,
      servicePort: _servicePort,
    );
    final guest = TogetherController(
      actions: guestActions,
      sessionStore: guestStore,
      sharedFiles: SharedPlaybackFileStore(),
      identityStore: InMemoryTogetherIdentityStore(clientId: 'guest-client'),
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
    expect(host.state.phase, TogetherPhase.hosting);
    expect(host.state.roomCode, '4321');
    expect(host.state.hasPeer, isFalse);

    await guest.joinRoom(code: '4321', nickname: '成员');
    expect(guest.state.phase, TogetherPhase.connected);
    expect(guest.state.roomCode, '4321');
    expect(guest.state.isHost, isFalse);
    await waitFor(() => host.state.hasPeer);
    expect(host.state.members, hasLength(2));
    expect(
      host.state.members.map((member) => member.nickname),
      containsAll(<String>['房主', '成员']),
    );

    // 成员本地点歌 → 发给房主执行 → 房主广播 → 成员同步。
    final song = testSong('s1', '第一首');
    guestActions.setState(
      guestActions.state.copyWith(
        currentSong: song,
        isPlaying: true,
        position: Duration.zero,
      ),
    );
    guest.onPlayerState(guestActions.state);
    await waitFor(
      () => hostActions.calls.contains('playSong:s1'),
      reason: '房主应执行成员的 playSong 请求',
    );
    await waitFor(() => guest.state.playback.song?.id == 's1');
    expect(host.state.playback.song?.id, 's1');
    expect(host.state.playback.actor, '成员');

    // 房主本地暂停 → 广播 → 成员端暂停并校准进度。
    hostActions.setState(
      hostActions.state.copyWith(
        isPlaying: false,
        position: const Duration(seconds: 20),
      ),
    );
    host.onPlayerState(hostActions.state);
    await waitFor(
      () => guestActions.calls.contains('pause'),
      reason: '成员应收到房主的暂停状态',
    );
    await waitFor(() => guest.state.playback.playing == false);

    // 双方文字聊天互达。
    guest.sendChat('你好');
    await waitFor(
      () => host.state.messages.any(
        (message) => !message.isSystem && message.text == '你好',
      ),
    );
    await waitFor(
      () => guest.state.messages.any(
        (message) => !message.isSystem && message.text == '你好',
      ),
      reason: '房主应把成员消息回送给成员展示',
    );
    host.sendChat('收到');
    await waitFor(
      () => guest.state.messages.any(
        (message) => !message.isSystem && message.text == '收到',
      ),
    );
    expect(host.state.messages.any((message) => message.isSystem), isTrue);

    // 成员离开：房主继续等待，场次记录保留聊天与点歌事件。
    await guest.leaveRoom();
    await waitFor(() => !host.state.hasPeer);
    expect(host.state.phase, TogetherPhase.hosting);
    await waitFor(() => guestStore.records.isNotEmpty);
    await waitFor(() => hostStore.records.isNotEmpty);
    expect(
      guestStore.records.first.events.any(
        (event) => event.type == 'chat' && event.detail == '你好',
      ),
      isTrue,
    );
    expect(
      hostStore.records.first.events.any(
        (event) => event.type == 'playSong' && event.detail == '第一首',
      ),
      isTrue,
    );
    expect(guestStore.records.first.peerNickname, '房主');
  });

  test('房间码错误时发现失败并给出提示', () async {
    final host = TogetherController(
      actions: FakePlaybackActions(),
      sessionStore: InMemoryTogetherSessionStore(),
      sharedFiles: SharedPlaybackFileStore(),
      identityStore: InMemoryTogetherIdentityStore(clientId: 'host-2'),
      codeGenerator: () => '1234',
      discoveryPort: _discoveryPort + 2,
      servicePort: _servicePort + 2,
    );
    final guest = TogetherController(
      actions: FakePlaybackActions(),
      sessionStore: InMemoryTogetherSessionStore(),
      sharedFiles: SharedPlaybackFileStore(),
      identityStore: InMemoryTogetherIdentityStore(clientId: 'guest-2'),
      discoveryPort: _discoveryPort + 2,
      connector: RoomConnector(
        finder: RoomFinder(
          discoveryPort: _discoveryPort + 2,
          attempts: 1,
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
    expect(host.state.phase, TogetherPhase.hosting);

    await guest.joinRoom(code: '9999', nickname: '成员');
    expect(guest.state.phase, TogetherPhase.idle);
    expect(guest.state.error, isNotNull);
  });

  test('房间已满时拒绝第二位成员', () async {
    final hostActions = FakePlaybackActions();
    final hostStore = InMemoryTogetherSessionStore();
    final host = TogetherController(
      actions: hostActions,
      sessionStore: hostStore,
      sharedFiles: SharedPlaybackFileStore(),
      identityStore: InMemoryTogetherIdentityStore(clientId: 'host-3'),
      codeGenerator: () => '5678',
      discoveryPort: _discoveryPort + 4,
      servicePort: _servicePort + 4,
    );
    TogetherController buildGuest(String id) => TogetherController(
      actions: FakePlaybackActions(),
      sessionStore: InMemoryTogetherSessionStore(),
      sharedFiles: SharedPlaybackFileStore(),
      identityStore: InMemoryTogetherIdentityStore(clientId: id),
      discoveryPort: _discoveryPort + 4,
      connector: RoomConnector(
        finder: RoomFinder(
          discoveryPort: _discoveryPort + 4,
          attempts: 2,
          attemptInterval: const Duration(milliseconds: 100),
        ),
      ),
    );
    final first = buildGuest('guest-a');
    final second = buildGuest('guest-b');
    addTearDown(() async {
      await host.leaveRoom();
      await first.leaveRoom();
      await second.leaveRoom();
      host.dispose();
      first.dispose();
      second.dispose();
    });

    await host.hostRoom('房主');
    await first.joinRoom(code: '5678', nickname: '甲');
    expect(first.state.phase, TogetherPhase.connected);
    await waitFor(() => host.state.hasPeer);

    await second.joinRoom(code: '5678', nickname: '乙');
    expect(second.state.phase, TogetherPhase.idle);
    expect(second.state.error, isNotNull);
    expect(host.state.members, hasLength(2));
  });

  test('手动地址可绕过广播直接连接房主', () async {
    final host = TogetherController(
      actions: FakePlaybackActions(),
      sessionStore: InMemoryTogetherSessionStore(),
      sharedFiles: SharedPlaybackFileStore(),
      identityStore: InMemoryTogetherIdentityStore(clientId: 'host-4'),
      codeGenerator: () => '2468',
      discoveryPort: _discoveryPort + 6,
      servicePort: _servicePort + 6,
    );
    final guest = TogetherController(
      actions: FakePlaybackActions(),
      sessionStore: InMemoryTogetherSessionStore(),
      sharedFiles: SharedPlaybackFileStore(),
      identityStore: InMemoryTogetherIdentityStore(clientId: 'guest-4'),
      discoveryPort: _discoveryPort + 6,
      connector: RoomConnector(
        finder: RoomFinder(
          discoveryPort: _discoveryPort + 6,
          attempts: 1,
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
    await guest.joinRoom(
      code: '2468',
      nickname: '成员',
      manualHost: '127.0.0.1',
      manualPort: host.state.manualAddress == null
          ? _servicePort + 6
          : int.parse(host.state.manualAddress!.split(':').last),
    );
    expect(guest.state.phase, TogetherPhase.connected);
    await waitFor(() => host.state.hasPeer);
  });

  test('协议版本不一致时握手被拒绝', () async {
    final host = TogetherController(
      actions: FakePlaybackActions(),
      sessionStore: InMemoryTogetherSessionStore(),
      sharedFiles: SharedPlaybackFileStore(),
      identityStore: InMemoryTogetherIdentityStore(clientId: 'host-5'),
      codeGenerator: () => '1357',
      discoveryPort: _discoveryPort + 8,
      servicePort: _servicePort + 8,
    );
    addTearDown(() async {
      await host.leaveRoom();
      host.dispose();
    });
    await host.hostRoom('房主');

    final connector = RoomConnector(
      finder: RoomFinder(
        discoveryPort: _discoveryPort + 8,
        attempts: 1,
        attemptInterval: const Duration(milliseconds: 100),
      ),
    );
    final found = await connector.discover('1357');
    expect(found, isNotNull);
    final link = await connector.connect(
      host: found!.host,
      port: found.port,
      code: '1357',
    );
    addTearDown(link.close);
    final messages = <Map<String, dynamic>>[];
    final sub = link.messages.listen(messages.add);
    addTearDown(sub.cancel);
    link.send(<String, dynamic>{
      'v': 99,
      'type': 'hello',
      'code': '1357',
      'clientId': 'future',
      'nickname': '新版本',
    });
    await waitFor(() => messages.isNotEmpty);
    expect(messages.first['type'], 'reject');
    expect(messages.first['reason'], 'version');
    expect(host.state.hasPeer, isFalse);
  });

  test('发现应答解析校验房间码与格式', () {
    final reply = RoomDiscovery.buildReply(
      code: '1234',
      port: 47812,
      nickname: '房主',
      hostClientId: 'h1',
    );
    final parsed = RoomDiscovery.parseReply(reply, code: '1234');
    expect(parsed, isNotNull);
    expect(parsed!.port, 47812);
    expect(parsed.nickname, '房主');
    expect(parsed.hostClientId, 'h1');
    expect(RoomDiscovery.parseReply(reply, code: '0000'), isNull);
    expect(RoomDiscovery.parseReply('garbage', code: '1234'), isNull);
    expect(RoomDiscovery.parseReply('TKR|1|1234|notaport|a|b', code: '1234'), isNull);
  });
}
