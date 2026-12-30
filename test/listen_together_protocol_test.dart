import 'package:flutter_test/flutter_test.dart';
import 'package:tingke/features/listen_together/domain/protocol.dart';
import 'package:tingke/features/listen_together/domain/room_models.dart';
import 'package:tingke/models/platform_type.dart';

import 'listen_together_test_support.dart';

void main() {
  test('SongRef 与 Song 互转并保留关键字段', () {
    final song = testSong('k1', '晴天', platform: PlatformType.kugou);
    final ref = SongRef.fromSong(song);
    expect(ref.id, 'k1');
    expect(ref.platform, 'kugou');
    expect(ref.name, '晴天');
    expect(ref.artist, '歌手');
    expect(ref.durationMs, 180000);

    final restored = SongRef.fromJson(ref.toJson());
    expect(restored, isNotNull);
    expect(restored!.sameTrack(ref), isTrue);

    final back = restored.toSong();
    expect(back.id, 'k1');
    expect(back.platform, PlatformType.kugou);
    expect(back.name, '晴天');
    expect(back.artistNames, '歌手');
  });

  test('SongRef.fromJson 丢弃缺少关键字段的数据', () {
    expect(SongRef.fromJson(null), isNull);
    expect(SongRef.fromJson(<String, dynamic>{'id': 'x'}), isNull);
    expect(
      SongRef.fromJson(<String, dynamic>{
        'id': 'x',
        'platform': 'kugou',
        'name': '',
      }),
      isNull,
    );
  });

  test('RoomPlaybackState 按房主时钟推算期望进度', () {
    const playback = RoomPlaybackState(
      version: 3,
      playing: true,
      positionMs: 10000,
      updatedAtMs: 100000,
    );
    // 本机时钟比房主慢 2000ms（offset = +2000），已过 3000ms。
    expect(
      playback.expectedPositionMs(localNowMs: 101000, clockOffsetMs: 2000),
      13000,
    );
    const paused = RoomPlaybackState(
      version: 4,
      playing: false,
      positionMs: 12000,
      updatedAtMs: 100000,
    );
    expect(
      paused.expectedPositionMs(localNowMs: 200000, clockOffsetMs: 0),
      12000,
    );
    // 时钟偏移为负且更新时间在未来时，不倒退进度。
    expect(
      playback.expectedPositionMs(localNowMs: 50000, clockOffsetMs: 0),
      10000,
    );
  });

  test('协议消息编解码保持类型、版本与负载', () {
    final welcome = RoomProtocol.welcome(
      code: '1234',
      playback: const RoomPlaybackState(version: 2, playing: true),
      members: const [
        RoomMember(
          clientId: 'host',
          nickname: '房主',
          isHost: true,
          joinedAtMs: 1,
        ),
      ],
      recentMessages: const [
        RoomChatMessage(
          id: 'm1',
          fromId: 'host',
          nickname: '房主',
          text: '你好',
          sentAtMs: 2,
        ),
      ],
    );
    final decoded = RoomProtocol.decode(RoomProtocol.encode(welcome));
    expect(decoded, isNotNull);
    expect(RoomProtocol.typeOf(decoded!), RoomProtocol.typeWelcome);
    expect(RoomProtocol.isSupportedVersion(decoded), isTrue);
    expect(RoomProtocol.parsePlayback(decoded['playback']).version, 2);
    expect(RoomProtocol.parseMembers(decoded['members']).single.nickname, '房主');
    expect(
      RoomProtocol.parseMessages(decoded['messages']).single.text,
      '你好',
    );

    final control = RoomProtocol.control(
      opId: 'op1',
      request: TogetherControlRequest(
        op: TogetherControlOp.playSong,
        song: SongRef.fromSong(testSong('k2', '七里香')),
        playing: true,
        positionMs: 5000,
      ),
    );
    final parsedControl = RoomProtocol.decode(RoomProtocol.encode(control))!;
    final request = TogetherControlRequest.fromJson(parsedControl);
    expect(request, isNotNull);
    expect(request!.op, TogetherControlOp.playSong);
    expect(request.song!.name, '七里香');
    expect(request.playing, isTrue);
    expect(request.positionMs, 5000);
  });

  test('协议解码拒绝非 JSON、缺类型与错误版本', () {
    expect(RoomProtocol.decode('not json'), isNull);
    expect(RoomProtocol.decode('[1,2]'), isNull);
    final noType = RoomProtocol.decode('{"v":1}');
    expect(RoomProtocol.typeOf(noType!), isNull);
    final wrongVersion = RoomProtocol.decode('{"v":99,"type":"hello"}');
    expect(RoomProtocol.isSupportedVersion(wrongVersion!), isFalse);
    expect(
      TogetherControlRequest.fromJson(<String, dynamic>{'op': 'unknown'}),
      isNull,
    );
    expect(
      TogetherControlRequest.fromJson(<String, dynamic>{'op': 'playSong'}),
      isNull,
    );
  });

  test('场次记录 JSON 往返保留事件', () {
    const record = TogetherSessionRecord(
      id: 'sess1',
      roomCode: '1234',
      role: 'host',
      selfNickname: '甲',
      peerNickname: '乙',
      startedAtMs: 100,
      endedAtMs: 200,
      events: [
        TogetherEventRecord(atMs: 110, type: 'playSong', actor: '乙', detail: '晴天'),
        TogetherEventRecord(atMs: 120, type: 'chat', actor: '甲', detail: '好听'),
        TogetherEventRecord(atMs: 130, type: 'seek', actor: '甲', positionMs: 30000),
      ],
    );
    final restored = TogetherSessionRecord.fromJson(record.toJson());
    expect(restored, isNotNull);
    expect(restored!.events.length, 3);
    expect(restored.chatCount, 1);
    expect(restored.songCount, 1);
    expect(restored.events.last.positionMs, 30000);
  });
}
