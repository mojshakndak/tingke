import 'dart:async';
import 'dart:io';

import '../domain/protocol.dart';
import 'room_discovery.dart';
import 'room_link.dart';

/// 房主手机内置的极简服务：局域网 WebSocket 服务 + UDP 房间码应答。
///
/// 只监听局域网地址，不接触公网；所有消息通过 [RoomLink] 交给控制器处理。
class RoomHostServer {
  RoomHostServer({
    required this.code,
    required this.nickname,
    required this.hostClientId,
    this.preferredPort = RoomDiscovery.defaultServicePort,
    this.discoveryPort = RoomDiscovery.defaultPort,
  });

  final String code;
  final String nickname;
  final String hostClientId;
  final int preferredPort;
  final int discoveryPort;

  HttpServer? _http;
  RoomAnnouncer? _announcer;
  final StreamController<RoomLink> _connections =
      StreamController<RoomLink>.broadcast();
  List<String> _localAddresses = const <String>[];

  Stream<RoomLink> get connections => _connections.stream;

  int get port => _http?.port ?? 0;

  List<String> get localAddresses => _localAddresses;

  Future<int> start() async {
    HttpServer http;
    try {
      http = await HttpServer.bind(InternetAddress.anyIPv4, preferredPort);
    } on SocketException {
      // 首选端口被占用时退回系统分配端口；房间码发现会广播实际端口。
      http = await HttpServer.bind(InternetAddress.anyIPv4, 0);
    }
    _http = http;

    final announcer = RoomAnnouncer(
      code: code,
      port: http.port,
      nickname: nickname,
      hostClientId: hostClientId,
      discoveryPort: discoveryPort,
    );
    try {
      await announcer.start();
    } catch (_) {
      await http.close(force: true);
      _http = null;
      rethrow;
    }
    _announcer = announcer;

    _localAddresses = await loadLocalIPv4Addresses();

    http.listen((request) async {
      final uri = request.uri;
      final valid =
          uri.path == '/ws' &&
          uri.queryParameters['code'] == code &&
          WebSocketTransformer.isUpgradeRequest(request);
      if (!valid) {
        request.response.statusCode = HttpStatus.notFound;
        try {
          await request.response.close();
        } catch (_) {
          // 客户端提前断开时忽略。
        }
        return;
      }
      try {
        final socket = await WebSocketTransformer.upgrade(request);
        if (_connections.isClosed) {
          await socket.close();
          return;
        }
        _connections.add(WebSocketRoomLink(socket));
      } catch (_) {
        // 握手失败直接丢弃该连接。
      }
    });

    return http.port;
  }

  Future<void> stop() async {
    await _announcer?.stop();
    _announcer = null;
    final http = _http;
    _http = null;
    if (http != null) {
      try {
        await http.close(force: true);
      } catch (_) {
        // 已关闭时忽略。
      }
    }
    if (!_connections.isClosed) {
      await _connections.close();
    }
  }

  static Future<List<String>> loadLocalIPv4Addresses() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      final addresses = <String>[];
      for (final interface in interfaces) {
        for (final address in interface.addresses) {
          if (!address.isLoopback && !address.isLinkLocal) {
            addresses.add(address.address);
          }
        }
      }
      return addresses;
    } catch (_) {
      return const <String>[];
    }
  }
}

/// 成员侧：发现房主并建立 WebSocket 连接。
class RoomConnector {
  RoomConnector({RoomFinder? finder}) : _finder = finder ?? RoomFinder();

  final RoomFinder _finder;

  Future<DiscoveredRoom?> discover(String code, {Duration? timeout}) {
    return _finder.find(
      code,
      timeout: timeout ?? const Duration(seconds: 3),
    );
  }

  Future<RoomLink> connect({
    required String host,
    required int port,
    required String code,
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final url =
        'ws://$host:$port/ws?code=${Uri.encodeQueryComponent(code)}';
    // 局域网直连不走系统代理：有些设备/环境配置了 HTTP 代理，
    // 走代理会把发往局域网 IP 的握手转给代理并得到 404。
    final client = HttpClient()..findProxy = ((_) => 'DIRECT');
    try {
      final socket = await WebSocket.connect(
        url,
        customClient: client,
      ).timeout(timeout);
      return WebSocketRoomLink(socket);
    } catch (_) {
      client.close(force: true);
      rethrow;
    }
  }
}

/// 协议里 hello 帧的读取辅助（房主握手与成员回应共用）。
Map<String, dynamic>? buildRejectForVersion(Map<String, dynamic> message) {
  if (!RoomProtocol.isSupportedVersion(message)) {
    return RoomProtocol.reject(RoomProtocol.rejectVersion);
  }
  return null;
}
