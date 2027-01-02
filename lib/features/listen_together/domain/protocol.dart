import 'dart:convert';

import 'room_models.dart';

/// 一起听局域网协议：JSON over WebSocket，所有消息带协议版本 [version]。
///
/// 房主是唯一权威：成员的所有控制请求都发给房主，房主按到达顺序执行后
/// 递增版本号广播 [typeState]；聊天、系统提示同样由房主广播。
class RoomProtocol {
  RoomProtocol._();

  static const int version = 1;

  static const String typeHello = 'hello';
  static const String typeWelcome = 'welcome';
  static const String typeReject = 'reject';
  static const String typeState = 'state';
  static const String typeControl = 'control';
  static const String typeChat = 'chat';
  static const String typeSystem = 'system';
  static const String typePing = 'ping';
  static const String typePong = 'pong';
  static const String typeLeave = 'leave';
  static const String typeError = 'error';
  static const String typeTransferRequest = 'transfer_request';
  static const String typeTransferBegin = 'transfer_begin';
  static const String typeTransferEnd = 'transfer_end';
  static const String typeTransferAbort = 'transfer_abort';
  static const String typeTransferUnavailable = 'transfer_unavailable';

  static const String rejectFull = 'full';
  static const String rejectVersion = 'version';
  static const String rejectCode = 'code';
  static const String rejectBadHello = 'bad_hello';

  static Map<String, dynamic> hello({
    required String code,
    required String clientId,
    required String nickname,
  }) {
    return {
      'v': version,
      'type': typeHello,
      'code': code,
      'clientId': clientId,
      'nickname': nickname,
    };
  }

  static Map<String, dynamic> welcome({
    required String code,
    required RoomPlaybackState playback,
    required List<RoomMember> members,
    required List<RoomChatMessage> recentMessages,
  }) {
    return {
      'v': version,
      'type': typeWelcome,
      'code': code,
      'playback': playback.toJson(),
      'members': members.map((member) => member.toJson()).toList(),
      'messages': recentMessages.map((message) => message.toJson()).toList(),
    };
  }

  static Map<String, dynamic> reject(String reason) => {
    'v': version,
    'type': typeReject,
    'reason': reason,
  };

  static Map<String, dynamic> state({
    required RoomPlaybackState playback,
    required List<RoomMember> members,
  }) {
    return {
      'v': version,
      'type': typeState,
      'playback': playback.toJson(),
      'members': members.map((member) => member.toJson()).toList(),
    };
  }

  static Map<String, dynamic> control({
    required String opId,
    required TogetherControlRequest request,
  }) {
    return {
      'v': version,
      'type': typeControl,
      'opId': opId,
      ...request.toJson(),
    };
  }

  static Map<String, dynamic> chat(RoomChatMessage message) => {
    'v': version,
    'type': typeChat,
    ...message.toJson(),
  };

  static Map<String, dynamic> system({
    required String id,
    required String text,
    required int sentAtMs,
  }) {
    return {
      'v': version,
      'type': typeSystem,
      'id': id,
      'fromId': 'system',
      'nickname': '',
      'text': text,
      'sentAtMs': sentAtMs,
      'isSystem': true,
    };
  }

  static Map<String, dynamic> ping(int t0) => {
    'v': version,
    'type': typePing,
    't0': t0,
  };

  static Map<String, dynamic> pong(int t0, int t1) => {
    'v': version,
    'type': typePong,
    't0': t0,
    't1': t1,
  };

  static Map<String, dynamic> leave() => {'v': version, 'type': typeLeave};

  static Map<String, dynamic> error(String message) => {
    'v': version,
    'type': typeError,
    'message': message,
  };

  static Map<String, dynamic> transferRequest({
    required String transferId,
    required SongRef song,
    bool prefetch = false,
  }) {
    return {
      'v': version,
      'type': typeTransferRequest,
      'transferId': transferId,
      'song': song.toJson(),
      if (prefetch) 'prefetch': true,
    };
  }

  static Map<String, dynamic> transferBegin({
    required String transferId,
    required SongRef song,
    int? totalBytes,
  }) {
    return {
      'v': version,
      'type': typeTransferBegin,
      'transferId': transferId,
      'song': song.toJson(),
      'totalBytes': ?totalBytes,
    };
  }

  static Map<String, dynamic> transferEnd({
    required String transferId,
    int? totalBytes,
  }) {
    return {
      'v': version,
      'type': typeTransferEnd,
      'transferId': transferId,
      'totalBytes': ?totalBytes,
    };
  }

  static Map<String, dynamic> transferAbort({
    required String transferId,
    String? reason,
  }) {
    return {
      'v': version,
      'type': typeTransferAbort,
      'transferId': transferId,
      'reason': ?reason,
    };
  }

  static Map<String, dynamic> transferUnavailable({
    required String transferId,
    required SongRef song,
  }) {
    return {
      'v': version,
      'type': typeTransferUnavailable,
      'transferId': transferId,
      'song': song.toJson(),
    };
  }

  static String encode(Map<String, dynamic> message) => jsonEncode(message);

  /// 解码失败或不是 JSON 对象时返回 `null`，调用方直接丢弃该帧。
  static Map<String, dynamic>? decode(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return Map<String, dynamic>.from(decoded);
    } catch (_) {
      return null;
    }
  }

  static String? typeOf(Map<String, dynamic> message) {
    final type = message['type'];
    return type is String ? type : null;
  }

  static bool isSupportedVersion(Map<String, dynamic> message) {
    return message['v'] == version;
  }

  static RoomPlaybackState parsePlayback(Object? raw) =>
      RoomPlaybackState.fromJson(raw);

  static List<RoomMember> parseMembers(Object? raw) {
    final members = <RoomMember>[];
    if (raw is List) {
      for (final item in raw) {
        final member = RoomMember.fromJson(item);
        if (member != null) members.add(member);
      }
    }
    return members;
  }

  static List<RoomChatMessage> parseMessages(Object? raw) {
    final messages = <RoomChatMessage>[];
    if (raw is List) {
      for (final item in raw) {
        final message = RoomChatMessage.fromJson(item);
        if (message != null) messages.add(message);
      }
    }
    return messages;
  }
}
