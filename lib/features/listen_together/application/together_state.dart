import 'package:flutter/foundation.dart';

import '../domain/room_models.dart';

enum TogetherPhase { idle, starting, hosting, joining, connected, error }

enum TogetherRole { host, guest }

@immutable
class TogetherState {
  final TogetherPhase phase;
  final TogetherRole? role;
  final String roomCode;
  final String selfId;
  final String nickname;
  final List<RoomMember> members;
  final RoomPlaybackState playback;
  final List<RoomChatMessage> messages;
  final String? error;
  final String? manualAddress;
  final List<String> localAddresses;
  final int clockOffsetMs;
  final List<TogetherSessionRecord> history;
  final bool hasPeer;
  final TogetherTransfer? transfer;
  final int togetherCacheBytes;

  const TogetherState({
    this.phase = TogetherPhase.idle,
    this.role,
    this.roomCode = '',
    this.selfId = '',
    this.nickname = '',
    this.members = const <RoomMember>[],
    this.playback = const RoomPlaybackState(),
    this.messages = const <RoomChatMessage>[],
    this.error,
    this.manualAddress,
    this.localAddresses = const <String>[],
    this.clockOffsetMs = 0,
    this.history = const <TogetherSessionRecord>[],
    this.hasPeer = false,
    this.transfer,
    this.togetherCacheBytes = 0,
  });

  bool get isHost => role == TogetherRole.host;

  bool get inRoom =>
      phase == TogetherPhase.hosting || phase == TogetherPhase.connected;

  bool get busy =>
      phase == TogetherPhase.starting || phase == TogetherPhase.joining;

  RoomMember? get peer {
    for (final member in members) {
      if (member.clientId != selfId) return member;
    }
    return null;
  }

  TogetherState copyWith({
    TogetherPhase? phase,
    TogetherRole? role,
    bool clearRole = false,
    String? roomCode,
    bool clearRoomCode = false,
    String? selfId,
    String? nickname,
    List<RoomMember>? members,
    RoomPlaybackState? playback,
    bool clearPlayback = false,
    List<RoomChatMessage>? messages,
    String? error,
    bool clearError = false,
    String? manualAddress,
    bool clearManualAddress = false,
    List<String>? localAddresses,
    int? clockOffsetMs,
    List<TogetherSessionRecord>? history,
    bool? hasPeer,
    TogetherTransfer? transfer,
    bool clearTransfer = false,
    int? togetherCacheBytes,
  }) {
    return TogetherState(
      phase: phase ?? this.phase,
      role: clearRole ? null : (role ?? this.role),
      roomCode: clearRoomCode ? '' : (roomCode ?? this.roomCode),
      selfId: selfId ?? this.selfId,
      nickname: nickname ?? this.nickname,
      members: members ?? this.members,
      playback: clearPlayback
          ? const RoomPlaybackState()
          : (playback ?? this.playback),
      messages: messages ?? this.messages,
      error: clearError ? null : (error ?? this.error),
      manualAddress: clearManualAddress
          ? null
          : (manualAddress ?? this.manualAddress),
      localAddresses: localAddresses ?? this.localAddresses,
      clockOffsetMs: clockOffsetMs ?? this.clockOffsetMs,
      history: history ?? this.history,
      hasPeer: hasPeer ?? this.hasPeer,
      transfer: clearTransfer ? null : (transfer ?? this.transfer),
      togetherCacheBytes: togetherCacheBytes ?? this.togetherCacheBytes,
    );
  }
}
