import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tingke/features/listen_together/data/room_discovery.dart';
import 'package:tingke/features/listen_together/domain/protocol.dart';
import 'package:tingke/features/listen_together/domain/room_models.dart';

import 'listen_together_test_support.dart';

void main() {
  test('presence 报文往返解析，且不会被当成查询回复', () {
    final raw = RoomDiscovery.buildPresence(
      code: '1234',
      port: 47812,
      nickname: '小明',
      hostClientId: 'cid-1',
    );
    final parsed = RoomDiscovery.parsePresence(raw, host: '192.168.1.20');
    expect(parsed, isNotNull);
    expect(parsed!.code, '1234');
    expect(parsed.port, 47812);
    expect(parsed.nickname, '小明');
    expect(parsed.host, '192.168.1.20');
    expect(parsed.hostClientId, 'cid-1');
    expect(RoomDiscovery.parsePresence('garbage', host: 'x'), isNull);
    expect(RoomDiscovery.parseReply(raw, code: '1234'), isNull);
  });

  test('扫描器把 presence 变成附近房间列表，去重并在过期后剔除', () async {
    const port = 47981;
    final scanner = NearbyRoomScanner(
      discoveryPort: port,
      staleAfter: const Duration(milliseconds: 300),
      tickInterval: const Duration(milliseconds: 100),
    );
    final updates = <List<DiscoveredRoom>>[];
    final sub = scanner.rooms.listen(updates.add);
    await scanner.start();
    addTearDown(() async {
      await sub.cancel();
      scanner.dispose();
    });

    final sender = await RawDatagramSocket.bind(
      InternetAddress.loopbackIPv4,
      0,
    );
    addTearDown(sender.close);
    final payload = utf8.encode(
      RoomDiscovery.buildPresence(
        code: '4321',
        port: 50000,
        nickname: '小明',
        hostClientId: 'cid-1',
      ),
    );
    // 发两次：扫描器应该按 (clientId, code) 去重，只剩一间房。
    sender.send(payload, InternetAddress.loopbackIPv4, port);
    sender.send(payload, InternetAddress.loopbackIPv4, port);

    await waitFor(
      () => updates.isNotEmpty && updates.last.length == 1,
      timeout: const Duration(seconds: 5),
      reason: '扫描器应收到 presence 并列出房间',
    );
    final room = updates.last.single;
    expect(room.code, '4321');
    expect(room.port, 50000);
    expect(room.nickname, '小明');
    expect(room.host, InternetAddress.loopbackIPv4.address);

    // 不再广播 → 超过 staleAfter 后从列表里消失。
    await waitFor(
      () => updates.last.isEmpty,
      timeout: const Duration(seconds: 5),
      reason: '过期的房间应从列表消失',
    );
  });

  test('房间播放状态带 nextSong 往返，老报文缺字段也能解析', () {
    const state = RoomPlaybackState(
      version: 3,
      song: SongRef(id: 'a', platform: 'kugou', name: 'A'),
      nextSong: SongRef(id: 'b', platform: 'kugou', name: 'B'),
      playing: true,
      positionMs: 1000,
      updatedAtMs: 2000,
      actor: '房主',
    );
    final decoded = RoomPlaybackState.fromJson(state.toJson());
    expect(decoded.song?.id, 'a');
    expect(decoded.nextSong?.id, 'b');

    final withoutNext = Map<String, dynamic>.from(state.toJson())
      ..remove('nextSong');
    expect(RoomPlaybackState.fromJson(withoutNext).nextSong, isNull);
  });

  test('预取请求带 prefetch 标记，普通请求不带', () {
    const song = SongRef(id: 'a', platform: 'kugou', name: 'A');
    final prefetch = RoomProtocol.transferRequest(
      transferId: 't1',
      song: song,
      prefetch: true,
    );
    expect(prefetch['prefetch'], isTrue);
    final normal = RoomProtocol.transferRequest(transferId: 't2', song: song);
    expect(normal.containsKey('prefetch'), isFalse);
  });
}
