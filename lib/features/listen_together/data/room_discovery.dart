import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// 局域网房间码发现（UDP 广播），不依赖公网或任何服务器。
///
/// 协议：
/// * 查询 `TKD|1|<房间码>` 广播到 [RoomDiscovery.defaultPort]；
/// * 房主单播回复 `TKR|1|<房间码>|<ws端口>|<昵称>|<房主clientId>`；
/// * 房主每秒广播一次 `TKP|1|<房间码>|<ws端口>|<昵称>|<房主clientId>`，
///   成员侧的 [NearbyRoomScanner] 靠它列出「附近的房间」（免输房间码）。
class RoomDiscovery {
  RoomDiscovery._();

  static const int defaultPort = 47811;
  static const int defaultServicePort = 47812;
  static const String queryPrefix = 'TKD|1|';
  static const String replyPrefix = 'TKR|1|';
  static const String presencePrefix = 'TKP|1|';

  static String buildQuery(String code) => '$queryPrefix$code';

  static String buildReply({
    required String code,
    required int port,
    required String nickname,
    required String hostClientId,
  }) {
    return '$replyPrefix$code|$port|$nickname|$hostClientId';
  }

  static String buildPresence({
    required String code,
    required int port,
    required String nickname,
    required String hostClientId,
  }) {
    return '$presencePrefix$code|$port|$nickname|$hostClientId';
  }

  /// 解析回复；不匹配房间码或格式不对返回 null。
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

  /// 解析 presence 广播；格式不对返回 null。[host] 是报文来源地址。
  static DiscoveredRoom? parsePresence(String raw, {required String host}) {
    if (!raw.startsWith(presencePrefix)) return null;
    final parts = raw.substring(presencePrefix.length).split('|');
    if (parts.length < 4) return null;
    final code = parts[0];
    final port = int.tryParse(parts[1]);
    if (code.isEmpty || port == null || port <= 0 || port > 65535) return null;
    final nickname = parts.sublist(2, parts.length - 1).join('|');
    return DiscoveredRoom(
      code: code,
      host: host,
      port: port,
      nickname: nickname,
      hostClientId: parts.last,
    );
  }

  /// 各网卡所在 /24 的定向广播地址。
  ///
  /// 部分路由器/手机会拦截 255.255.255.255 的受限广播，补发定向广播能把
  /// 发现成功率拉回来。
  static Future<List<String>> subnetBroadcastAddresses() async {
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

/// 房主侧的发现应答器：监听 UDP 查询并单播回复自己的服务端口，
/// 同时每秒广播一次 presence 让附近的人直接看到这个房间。
class RoomAnnouncer {
  RoomAnnouncer({
    required this.code,
    required this.port,
    required this.nickname,
    required this.hostClientId,
    this.discoveryPort = RoomDiscovery.defaultPort,
    this.presenceInterval = const Duration(seconds: 1),
  });

  final String code;
  final int port;
  final String nickname;
  final String hostClientId;
  final int discoveryPort;
  final Duration presenceInterval;

  RawDatagramSocket? _socket;
  Timer? _presenceTimer;
  List<String> _broadcastTargets = const <String>[];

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
      final raw = utf8.decode(datagram.data, allowMalformed: true).trim();
      if (raw != RoomDiscovery.buildQuery(code)) return;
      final reply = RoomDiscovery.buildReply(
        code: code,
        port: port,
        nickname: nickname,
        hostClientId: hostClientId,
      );
      try {
        socket.send(utf8.encode(reply), datagram.address, datagram.port);
      } catch (_) {
        // 对端已关闭端口时忽略。
      }
    });
    _broadcastTargets = await RoomDiscovery.subnetBroadcastAddresses();
    _announcePresence();
    _presenceTimer = Timer.periodic(
      presenceInterval,
      (_) => _announcePresence(),
    );
  }

  void _announcePresence() {
    final socket = _socket;
    if (socket == null) return;
    final payload = utf8.encode(
      RoomDiscovery.buildPresence(
        code: code,
        port: port,
        nickname: nickname,
        hostClientId: hostClientId,
      ),
    );
    try {
      socket.send(payload, InternetAddress('255.255.255.255'), discoveryPort);
    } catch (_) {
      // 某些网络禁用受限广播，继续尝试定向广播。
    }
    for (final target in _broadcastTargets) {
      try {
        socket.send(payload, InternetAddress(target), discoveryPort);
      } catch (_) {
        // 忽略不可用的广播目标。
      }
    }
  }

  Future<void> stop() async {
    _presenceTimer?.cancel();
    _presenceTimer = null;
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
        final raw = utf8.decode(datagram!.data, allowMalformed: true).trim();
        final parsed = RoomDiscovery.parseReply(raw, code: trimmed);
        if (parsed == null) continue;
        finish(parsed.withHost(datagram.address.address));
        return;
      }
    });

    final query = utf8.encode(RoomDiscovery.buildQuery(trimmed));
    final targets = <String>{...extraTargets};
    targets.addAll(await RoomDiscovery.subnetBroadcastAddresses());
    void broadcast() {
      if (completer.isCompleted) return;
      try {
        socket!.send(query, InternetAddress('255.255.255.255'), discoveryPort);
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
}

/// 成员侧：监听局域网内房主的 presence 广播，维护「附近房间」列表（免输房间码）。
///
/// 同一设备同一时间只应有一个实例在跑：房主端的 [RoomAnnouncer] 也要绑
/// [discoveryPort]，进房前必须先调用 [stop]。
class NearbyRoomScanner {
  NearbyRoomScanner({
    this.discoveryPort = RoomDiscovery.defaultPort,
    this.staleAfter = const Duration(seconds: 5),
    this.tickInterval = const Duration(milliseconds: 800),
  });

  final int discoveryPort;

  /// 多久没再收到同一个房间的广播就把它从列表里去掉。
  final Duration staleAfter;
  final Duration tickInterval;

  RawDatagramSocket? _socket;
  StreamSubscription<RawSocketEvent>? _subscription;
  Timer? _timer;
  final Map<String, _SeenNearbyRoom> _seen = <String, _SeenNearbyRoom>{};
  String _lastSignature = '';
  final StreamController<List<DiscoveredRoom>> _controller =
      StreamController<List<DiscoveredRoom>>.broadcast();

  Stream<List<DiscoveredRoom>> get rooms => _controller.stream;

  Future<void> start() async {
    if (_socket != null) return;
    try {
      final socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        discoveryPort,
        reuseAddress: true,
      );
      socket.broadcastEnabled = true;
      _socket = socket;
      _subscription = socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        Datagram? datagram;
        while ((datagram = socket.receive()) != null) {
          final raw = utf8.decode(datagram!.data, allowMalformed: true).trim();
          final parsed = RoomDiscovery.parsePresence(
            raw,
            host: datagram.address.address,
          );
          if (parsed == null) continue;
          _seen['${parsed.hostClientId}|${parsed.code}'] = _SeenNearbyRoom(
            room: parsed,
            seenAt: DateTime.now(),
          );
        }
      });
      _timer = Timer.periodic(tickInterval, (_) => _emit());
    } catch (_) {
      // 端口被占用或网络不可用时静默放弃，手动输入房间码仍可用。
      await _stopInternal();
    }
  }

  Future<void> stop() async {
    await _stopInternal();
    _seen.clear();
    _lastSignature = '';
  }

  void dispose() {
    unawaited(stop());
    unawaited(_controller.close());
  }

  Future<void> _stopInternal() async {
    _timer?.cancel();
    _timer = null;
    await _subscription?.cancel();
    _subscription = null;
    _socket?.close();
    _socket = null;
  }

  void _emit() {
    if (_controller.isClosed) return;
    final now = DateTime.now();
    _seen.removeWhere((_, value) => now.difference(value.seenAt) > staleAfter);
    final list = _seen.values.map((item) => item.room).toList()
      ..sort((a, b) {
        final byName = a.nickname.compareTo(b.nickname);
        if (byName != 0) return byName;
        return a.code.compareTo(b.code);
      });
    final signature = list
        .map((room) => '${room.host}|${room.port}|${room.code}')
        .join(',');
    if (signature == _lastSignature) return;
    _lastSignature = signature;
    _controller.add(list);
  }
}

class _SeenNearbyRoom {
  const _SeenNearbyRoom({required this.room, required this.seenAt});

  final DiscoveredRoom room;
  final DateTime seenAt;
}
