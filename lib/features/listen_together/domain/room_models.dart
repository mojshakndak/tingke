import 'package:tingke/models/artist.dart';
import 'package:tingke/models/platform_type.dart';
import 'package:tingke/models/song.dart';

/// 一起听房间里的歌曲引用：只携带跨设备识别与展示所需的最小字段，
/// 不包含任何播放地址或登录态（音频流由各端自己用本机音源获取）。
class SongRef {
  final String id;
  final String platform;
  final String name;
  final String artist;
  final int durationMs;
  final String? coverUrl;

  const SongRef({
    required this.id,
    required this.platform,
    required this.name,
    this.artist = '',
    this.durationMs = 0,
    this.coverUrl,
  });

  factory SongRef.fromSong(Song song) {
    return SongRef(
      id: song.id,
      platform: song.platform.name,
      name: song.name,
      artist: song.artistNames,
      durationMs: song.duration.inMilliseconds,
      coverUrl: song.coverUrl,
    );
  }

  Song toSong() {
    final parsed = PlatformType.tryParse(platform) ?? PlatformType.local;
    return Song(
      id: id,
      platform: parsed,
      name: name,
      artists: artist.isEmpty
          ? const <Artist>[]
          : <Artist>[Artist(id: '', name: artist)],
      duration: Duration(milliseconds: durationMs < 0 ? 0 : durationMs),
      coverUrl: coverUrl,
    );
  }

  bool sameTrack(SongRef? other) =>
      other != null && other.id == id && other.platform == platform;

  Map<String, dynamic> toJson() => {
    'id': id,
    'platform': platform,
    'name': name,
    'artist': artist,
    'durationMs': durationMs,
    if (coverUrl != null) 'coverUrl': coverUrl,
  };

  static SongRef? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id']?.toString() ?? '';
    final platform = raw['platform']?.toString() ?? '';
    final name = raw['name']?.toString() ?? '';
    if (id.isEmpty || platform.isEmpty || name.isEmpty) return null;
    return SongRef(
      id: id,
      platform: platform,
      name: name,
      artist: raw['artist']?.toString() ?? '',
      durationMs: _asInt(raw['durationMs']),
      coverUrl: raw['coverUrl']?.toString(),
    );
  }
}

class RoomMember {
  final String clientId;
  final String nickname;
  final bool isHost;
  final int joinedAtMs;

  const RoomMember({
    required this.clientId,
    required this.nickname,
    required this.isHost,
    required this.joinedAtMs,
  });

  Map<String, dynamic> toJson() => {
    'clientId': clientId,
    'nickname': nickname,
    'isHost': isHost,
    'joinedAtMs': joinedAtMs,
  };

  static RoomMember? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final clientId = raw['clientId']?.toString() ?? '';
    if (clientId.isEmpty) return null;
    return RoomMember(
      clientId: clientId,
      nickname: raw['nickname']?.toString() ?? '',
      isHost: raw['isHost'] == true,
      joinedAtMs: _asInt(raw['joinedAtMs']),
    );
  }
}

/// 房间当前播放状态。由房主串行更新并递增 [version]，
/// [updatedAtMs] 是房主本地时钟（epoch ms），客户端结合时钟偏移换算期望进度。
class RoomPlaybackState {
  final int version;
  final SongRef? song;

  /// 房主算好的下一首（随机 / 单曲循环时不提供）。成员靠它提前预取音频。
  final SongRef? nextSong;
  final bool playing;
  final int positionMs;
  final int updatedAtMs;
  final String? actor;

  const RoomPlaybackState({
    this.version = 0,
    this.song,
    this.nextSong,
    this.playing = false,
    this.positionMs = 0,
    this.updatedAtMs = 0,
    this.actor,
  });

  RoomPlaybackState copyWith({
    int? version,
    SongRef? song,
    bool clearSong = false,
    SongRef? nextSong,
    bool clearNextSong = false,
    bool? playing,
    int? positionMs,
    int? updatedAtMs,
    String? actor,
  }) {
    return RoomPlaybackState(
      version: version ?? this.version,
      song: clearSong ? null : (song ?? this.song),
      nextSong: clearNextSong ? null : (nextSong ?? this.nextSong),
      playing: playing ?? this.playing,
      positionMs: positionMs ?? this.positionMs,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
      actor: actor ?? this.actor,
    );
  }

  /// 按当前本地时钟推算房间期望播放位置。
  ///
  /// [clockOffsetMs] = 房主时钟 - 本机时钟。
  int expectedPositionMs({
    required int localNowMs,
    required int clockOffsetMs,
  }) {
    if (!playing) return positionMs < 0 ? 0 : positionMs;
    final hostNow = localNowMs + clockOffsetMs;
    final elapsed = hostNow - updatedAtMs;
    final value = positionMs + (elapsed > 0 ? elapsed : 0);
    return value < 0 ? 0 : value;
  }

  Map<String, dynamic> toJson() => {
    'version': version,
    if (song != null) 'song': song!.toJson(),
    if (nextSong != null) 'nextSong': nextSong!.toJson(),
    'playing': playing,
    'positionMs': positionMs,
    'updatedAtMs': updatedAtMs,
    if (actor != null) 'actor': actor,
  };

  static RoomPlaybackState fromJson(Object? raw) {
    if (raw is! Map) return const RoomPlaybackState();
    return RoomPlaybackState(
      version: _asInt(raw['version']),
      song: SongRef.fromJson(raw['song']),
      nextSong: SongRef.fromJson(raw['nextSong']),
      playing: raw['playing'] == true,
      positionMs: _asInt(raw['positionMs']),
      updatedAtMs: _asInt(raw['updatedAtMs']),
      actor: raw['actor']?.toString(),
    );
  }
}

/// 房间消息：普通聊天或系统提示（进房、切歌、快进等）。
class RoomChatMessage {
  final String id;
  final String fromId;
  final String nickname;
  final String text;
  final int sentAtMs;
  final bool isSystem;

  const RoomChatMessage({
    required this.id,
    required this.fromId,
    required this.nickname,
    required this.text,
    required this.sentAtMs,
    this.isSystem = false,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'fromId': fromId,
    'nickname': nickname,
    'text': text,
    'sentAtMs': sentAtMs,
    if (isSystem) 'isSystem': true,
  };

  static RoomChatMessage? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id']?.toString() ?? '';
    final text = raw['text']?.toString() ?? '';
    if (id.isEmpty || text.isEmpty) return null;
    return RoomChatMessage(
      id: id,
      fromId: raw['fromId']?.toString() ?? '',
      nickname: raw['nickname']?.toString() ?? '',
      text: text,
      sentAtMs: _asInt(raw['sentAtMs']),
      isSystem: raw['isSystem'] == true,
    );
  }
}

/// 控制操作种类：双方都可以发起，房主串行执行。
enum TogetherControlOp { play, pause, seek, next, previous, playSong }

/// 本地播放器变化转成的待上报操作。
class TogetherControlRequest {
  final TogetherControlOp op;
  final SongRef? song;
  final int? positionMs;
  final bool? playing;

  const TogetherControlRequest({
    required this.op,
    this.song,
    this.positionMs,
    this.playing,
  });

  Map<String, dynamic> toJson() => {
    'op': op.name,
    if (song != null) 'song': song!.toJson(),
    if (positionMs != null) 'positionMs': positionMs,
    if (playing != null) 'playing': playing,
  };

  static TogetherControlRequest? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final opName = raw['op']?.toString();
    TogetherControlOp? op;
    for (final candidate in TogetherControlOp.values) {
      if (candidate.name == opName) {
        op = candidate;
        break;
      }
    }
    if (op == null) return null;
    final song = SongRef.fromJson(raw['song']);
    if (op == TogetherControlOp.playSong && song == null) return null;
    final position = raw['positionMs'];
    return TogetherControlRequest(
      op: op,
      song: song,
      positionMs: position is num ? position.toInt() : null,
      playing: raw['playing'] is bool ? raw['playing'] as bool : null,
    );
  }
}

/// 房间内的一次事件，用于保存“本次一起听”记录。
class TogetherEventRecord {
  final int atMs;
  final String type;
  final String actor;
  final String detail;
  final int? positionMs;

  const TogetherEventRecord({
    required this.atMs,
    required this.type,
    required this.actor,
    this.detail = '',
    this.positionMs,
  });

  Map<String, dynamic> toJson() => {
    'atMs': atMs,
    'type': type,
    'actor': actor,
    if (detail.isNotEmpty) 'detail': detail,
    if (positionMs != null) 'positionMs': positionMs,
  };

  static TogetherEventRecord? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final type = raw['type']?.toString() ?? '';
    if (type.isEmpty) return null;
    final position = raw['positionMs'];
    return TogetherEventRecord(
      atMs: _asInt(raw['atMs']),
      type: type,
      actor: raw['actor']?.toString() ?? '',
      detail: raw['detail']?.toString() ?? '',
      positionMs: position is num ? position.toInt() : null,
    );
  }
}

/// 一次一起听场次的本地记录（两端各自保存）。
class TogetherSessionRecord {
  final String id;
  final String roomCode;
  final String role;
  final String selfNickname;
  final String peerNickname;
  final int startedAtMs;
  final int endedAtMs;
  final List<TogetherEventRecord> events;

  const TogetherSessionRecord({
    required this.id,
    required this.roomCode,
    required this.role,
    required this.selfNickname,
    required this.peerNickname,
    required this.startedAtMs,
    required this.endedAtMs,
    required this.events,
  });

  int get chatCount => events.where((event) => event.type == 'chat').length;

  int get songCount => events
      .where((event) => event.type == 'playSong' && event.detail.isNotEmpty)
      .map((event) => event.detail)
      .toSet()
      .length;

  Map<String, dynamic> toJson() => {
    'id': id,
    'roomCode': roomCode,
    'role': role,
    'selfNickname': selfNickname,
    'peerNickname': peerNickname,
    'startedAtMs': startedAtMs,
    'endedAtMs': endedAtMs,
    'events': events.map((event) => event.toJson()).toList(),
  };

  static TogetherSessionRecord? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id']?.toString() ?? '';
    if (id.isEmpty) return null;
    final rawEvents = raw['events'];
    final events = <TogetherEventRecord>[];
    if (rawEvents is List) {
      for (final item in rawEvents) {
        final parsed = TogetherEventRecord.fromJson(item);
        if (parsed != null) events.add(parsed);
      }
    }
    return TogetherSessionRecord(
      id: id,
      roomCode: raw['roomCode']?.toString() ?? '',
      role: raw['role']?.toString() ?? 'guest',
      selfNickname: raw['selfNickname']?.toString() ?? '',
      peerNickname: raw['peerNickname']?.toString() ?? '',
      startedAtMs: _asInt(raw['startedAtMs']),
      endedAtMs: _asInt(raw['endedAtMs']),
      events: events,
    );
  }
}

/// 跨端传歌进度（一方无法播放当前歌曲时，由能播放的一方经房间连接传过来）。
class TogetherTransfer {
  final String transferId;
  final SongRef song;
  final bool sending;
  final bool waiting;
  final int transferredBytes;
  final int? totalBytes;

  const TogetherTransfer({
    required this.transferId,
    required this.song,
    required this.sending,
    this.waiting = false,
    this.transferredBytes = 0,
    this.totalBytes,
  });

  double? get progress {
    final total = totalBytes;
    if (total == null || total <= 0) return null;
    return (transferredBytes / total).clamp(0.0, 1.0);
  }

  TogetherTransfer copyWith({
    int? transferredBytes,
    int? totalBytes,
    bool? waiting,
  }) {
    return TogetherTransfer(
      transferId: transferId,
      song: song,
      sending: sending,
      waiting: waiting ?? this.waiting,
      transferredBytes: transferredBytes ?? this.transferredBytes,
      totalBytes: totalBytes ?? this.totalBytes,
    );
  }
}

int _asInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value) ?? 0;
  return 0;
}
