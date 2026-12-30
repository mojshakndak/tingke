import 'dart:async';
import 'dart:io';

import '../domain/protocol.dart';

/// 一条已建立的消息通道（房主与成员各持一端）。
///
/// 文本帧承载 JSON 协议消息；二进制帧用于跨端传歌的音频分片。
abstract class RoomLink {
  Stream<Map<String, dynamic>> get messages;

  Stream<List<int>> get binaryMessages;

  void send(Map<String, dynamic> message);

  void sendBinary(List<int> bytes);

  Future<void> close();
}

/// 基于 `dart:io` WebSocket 的通道实现；不依赖任何原生插件。
class WebSocketRoomLink implements RoomLink {
  WebSocketRoomLink(this._socket) {
    _subscription = _socket.listen(
      (data) {
        if (data is String) {
          final message = RoomProtocol.decode(data);
          if (message != null && !_messages.isClosed) {
            _messages.add(message);
          }
          return;
        }
        if (data is List<int>) {
          if (!_binaryMessages.isClosed) {
            _binaryMessages.add(data);
          }
        }
      },
      onDone: () {
        unawaited(_closeStreams());
      },
      onError: (_) {
        unawaited(_closeStreams());
      },
      cancelOnError: false,
    );
  }

  final WebSocket _socket;
  late final StreamSubscription<dynamic> _subscription;
  // 同步派发保证文本帧（transfer_begin）先于紧随其后的二进制音频分片被处理。
  final StreamController<Map<String, dynamic>> _messages =
      StreamController<Map<String, dynamic>>.broadcast(sync: true);
  final StreamController<List<int>> _binaryMessages =
      StreamController<List<int>>.broadcast(sync: true);

  @override
  Stream<Map<String, dynamic>> get messages => _messages.stream;

  @override
  Stream<List<int>> get binaryMessages => _binaryMessages.stream;

  @override
  void send(Map<String, dynamic> message) {
    if (_socket.readyState != WebSocket.open) return;
    try {
      _socket.add(RoomProtocol.encode(message));
    } catch (_) {
      // 对端刚断开时写入可能抛异常，忽略即可，由 onDone 驱动清理。
    }
  }

  @override
  void sendBinary(List<int> bytes) {
    if (_socket.readyState != WebSocket.open) return;
    try {
      _socket.add(bytes);
    } catch (_) {
      // 对端刚断开时忽略。
    }
  }

  @override
  Future<void> close() async {
    await _subscription.cancel();
    try {
      await _socket.close();
    } catch (_) {
      // 已关闭的连接忽略。
    }
    await _closeStreams();
  }

  Future<void> _closeStreams() async {
    if (!_messages.isClosed) await _messages.close();
    if (!_binaryMessages.isClosed) await _binaryMessages.close();
  }
}
