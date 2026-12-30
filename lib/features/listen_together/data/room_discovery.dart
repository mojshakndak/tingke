import 'dart:async';
import 'dart:io';

/// 局域网房间码发现（UDP 广播），不依赖公网或任何服务器。
///
/// 协议：
/// * 查询 `TKD|1|<房间码>` 广播到 [RoomDiscovery.defaultPort]；
/// * 房主单播回复 `TKR|1|<房间码>|<ws端口>|<昵称>|<房主clientId>`。
class RoomDiscovery {
  RoomDiscovery._();

  static const int defaultPort = 47811;
  static const int defaultServicePort = 47812;
  static const String queryPrefix = 'TKD|1|';
  static const String replyPrefix = 'TKR|1|';

  static String buildQuery(String code) => '$queryPrefix$code';

  static String buildReply({
    required String code,
    required int port,
    required String nickname,
    required String hostClientId,
  }) {
    return '$replyPrefix$code|$port|$nickname|$hostClientId';
  }

  /// 解析回复；不匹配房间码或格式不对返回 `null`。
  static DiscoveredRoom? parseReply(String raw, {required String code}) {
    if (!raw.startsWith(replyPrefix)) return null;
    final parts = raw.substring(replyPrefix.length).split('|');
    if (parts.length < 4) return null;
    if (parts[0] != code) return null;
    final port = int.tryParse(parts[1]);
    if (port == null || port <= 0 || port > 65535) return null;
    final nickname = parts.sublist(2, parts.length - 1).join('|');
    return DiscoveredRoom(
      code: code,
      host: '',
      port: port,
      nickname: nickname,
      hostClientId: parts.last,
    );
  }
}

class DiscoveredRoom {
  final String code;
  final String host;
  final int port;
  final String nickname;
  final String hostClientId;

  const DiscoveredRoom({
    required this.code,
    required this.host,
    required this.port,
    required this.nickname,
    required this.hostClientId,
  });

  DiscoveredRoom withHost(String value) => DiscoveredRoom(
    code: code,
    host: value,
    port: port,
    nickname: nickname,
    hostClientId: hostClientId,
  );

  String get address => '$host:$port';
}

/// 房主侧的发现应答器：监听 UDP 查询并单播回复自己的服务端口。
class RoomAnnouncer {
  RoomAnnouncer({
    required this.code,
    required this.port,
    required this.nickname,
    required this.hostClientId,
    this.discoveryPort = RoomDiscovery.defaultPort,
  });

  final String code;
  final int port;
  final String nickname;
  final String hostClientId;
  final int discoveryPort;

  RawDatagramSocket? _socket;

  Future<void> start() async {
    final socket = await RawDatagramSocket.bind(
      InternetAddress.anyIPv4,
      discoveryPort,
      reuseAddress: true,
    );
    socket.broadcastEnabled = true;
    _socket = socket;
    socket.listen((event) {
      if (event != RawSocketEvent.read) return;
      final datagram = socket.receive();
      if (datagram == null) return;
      final raw = String.fromCharCodes(datagram.data).trim();
      if (raw != RoomDiscovery.buildQuery(code)) return;
      final reply = RoomDiscovery.buildReply(
        code: code,
        port: port,
        nickname: nickname,
        hostClientId: hostClientId,
      );
      try {
        socket.send(reply.codeUnits, datagram.address, datagram.port);
      } catch (_) {
        // 对端已关闭端口时忽略。
      }
    });
  }

  Future<void> stop() async {
    _socket?.close();
    _socket = null;
  }
}

/// 成员侧的房间发现：广播查询并等待房主回复。
class RoomFinder {
  RoomFinder({
    this.discoveryPort = RoomDiscovery.defaultPort,
    this.attempts = 3,
    this.attemptInterval = const Duration(milliseconds: 350),
  });

  final int discoveryPort;
  final int attempts;
  final Duration attemptInterval;

  Future<DiscoveredRoom?> find(
    String code, {
    Duration timeout = const Duration(seconds: 3),
    List<String> extraTargets = const ['127.0.0.1'],
  }) async {
    final trimmed = code.trim();
    if (trimmed.isEmpty) return null;

    RawDatagramSocket? socket;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;
    } catch (_) {
      return null;
    }

    final completer = Completer<DiscoveredRoom?>();
    final timers = <Timer>[];

    void finish(DiscoveredRoom? result) {
      if (completer.isCompleted) return;
      completer.complete(result);
    }

    final subscription = socket.listen((event) {
      if (event != RawSocketEvent.read) return;
      Datagram? datagram;
      while ((datagram = socket!.receive()) != null) {
        final raw = String.fromCharCodes(datagram!.data).trim();
        final parsed = RoomDiscovery.parseReply(raw, code: trimmed);
        if (parsed == null) continue;
        finish(parsed.withHost(datagram.address.address));
        return;
      }
    });

    final query = RoomDiscovery.buildQuery(trimmed).codeUnits;
    final targets = <String>{...extraTargets};
    targets.addAll(await _subnetBroadcastAddresses());
    void broadcast() {
      if (completer.isCompleted) return;
      try {
        socket!.send(
          query,
          InternetAddress('255.255.255.255'),
          discoveryPort,
        );
      } catch (_) {
        // 某些网络禁用广播，继续尝试其他目标。
      }
      for (final target in targets) {
        try {
          final address = InternetAddress(target);
          socket!.send(query, address, discoveryPort);
        } catch (_) {
          // 忽略不可用的回退目标。
        }
      }
    }

    broadcast();
    for (var i = 1; i < attempts; i++) {
      timers.add(Timer(attemptInterval * i, broadcast));
    }
    timers.add(Timer(timeout, () => finish(null)));

    final result = await completer.future;
    for (final timer in timers) {
      timer.cancel();
    }
    await subscription.cancel();
    socket.close();
    return result;
  }

  /// 部分路由器/手机会拦截 255.255.255.255 的受限广播，
  /// 补发各网卡所在 /24 子网的定向广播提高发现成功率。
  static Future<List<String>> _subnetBroadcastAddresses() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      final result = <String>[];
      for (final interface in interfaces) {
        for (final address in interface.addresses) {
          final parts = address.address.split('.');
          if (parts.length != 4) continue;
          result.add('${parts[0]}.${parts[1]}.${parts[2]}.255');
        }
      }
      return result;
    } catch (_) {
      return const <String>[];
    }
  }
}
