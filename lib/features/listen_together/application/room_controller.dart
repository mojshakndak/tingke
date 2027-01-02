import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:tingke/features/player/presentation/providers/player_provider.dart';
import 'package:tingke/models/song.dart';
import 'package:tingke/tingke/l10n/tingke_strings.dart';

import '../data/identity_store.dart';
import '../data/relay_audio_source.dart';
import '../data/room_discovery.dart';
import '../data/room_host_server.dart';
import '../data/room_link.dart';
import '../data/session_store.dart';
import '../data/shared_playback_file_store.dart';
import '../data/together_cache_store.dart';
import '../domain/protocol.dart';
import '../domain/room_models.dart';
import 'playback_bridge.dart';
import 'together_state.dart';

/// 一起听房间控制器。
///
/// 房主手机既是服务端也是客户端：创建房间后启动局域网服务与 UDP 应答，
/// 自己作为权威串行执行双方的控制请求；成员只连接房主并跟随广播状态。
class TogetherController extends StateNotifier<TogetherState> {
  TogetherController({
    required PlaybackActions actions,
    required TogetherSessionStore sessionStore,
    required TogetherIdentityStore identityStore,
    required this.sharedFiles,
    RelayAudioSource? relaySource,
    Future<String> Function()? relayTempDir,
    RoomConnector? connector,
    Future<RoomHostServer> Function({
      required String code,
      required String nickname,
      required String hostClientId,
      required int discoveryPort,
      required int preferredPort,
    })?
    serverFactory,
    DateTime Function()? now,
    String Function()? codeGenerator,
    this.discoveryPort = RoomDiscovery.defaultPort,
    this.servicePort = RoomDiscovery.defaultServicePort,
  }) : _actions = actions,
       _store = sessionStore,
       _identity = identityStore,
       _relaySource = relaySource ?? PlatformRelayAudioSource(),
       _relayTempDir = relayTempDir ?? _defaultRelayTempDir,
       _now = now ?? DateTime.now,
       _codeGenerator = codeGenerator ?? _randomRoomCode,
       _connector =
           connector ??
           RoomConnector(finder: RoomFinder(discoveryPort: discoveryPort)),
       _serverFactory = serverFactory ?? _defaultServerFactory,
       super(const TogetherState()) {
    _cacheStore = TogetherCacheStore(tempDir: _relayTempDir);
    _bridge = PlaybackBridge(
      actions: actions,
      onLocalControl: _onLocalControl,
      onRemotePlayFailed: _onRemotePlayFailed,
      now: _now,
    );
    unawaited(_loadInitial());
  }

  final PlaybackActions _actions;
  final TogetherSessionStore _store;
  final TogetherIdentityStore _identity;
  final SharedPlaybackFileStore sharedFiles;
  final RelayAudioSource _relaySource;
  final Future<String> Function() _relayTempDir;
  final DateTime Function() _now;
  late final TogetherCacheStore _cacheStore;
  final String Function() _codeGenerator;
  final RoomConnector _connector;
  final Future<RoomHostServer> Function({
    required String code,
    required String nickname,
    required String hostClientId,
    required int discoveryPort,
    required int preferredPort,
  })
  _serverFactory;
  final int discoveryPort;
  final int servicePort;

  late final PlaybackBridge _bridge;

  RoomHostServer? _server;
  StreamSubscription<RoomLink>? _serverConnectionSub;
  final Map<RoomLink, _HostPeer> _hostPeers = <RoomLink, _HostPeer>{};

  RoomLink? _guestLink;
  StreamSubscription<Map<String, dynamic>>? _guestSub;
  Completer<void>? _joinCompleter;

  Timer? _pingTimer;
  int? _pendingPingT0;
  int _bestRttMs = 1 << 30;
  int _clockOffsetMs = 0;

  // 连接稳定性：成员侧心跳看门狗 + 掉线自动重连
  Timer? _livenessTimer;
  int _lastHostMessageAtMs = 0;
  bool _reconnecting = false;
  String? _lastHostAddress;
  int? _lastHostPort;
  int _welcomeCount = 0;

  // 预取：离歌曲结束 10 秒时向房主要下一首
  Timer? _preloadTimer;
  final Set<String> _prefetchedKeys = <String>{};
  bool _pendingRequestPrefetch = false;
  bool _incomingIsPrefetch = false;

  /// 传歌进度刷新节流：每个分片都改 state 会让整个房间页跟着重建。
  int _lastIncomingProgressAtMs = 0;

  TogetherRole? _role;
  String _clientId = '';
  String _selfNickname = '';
  String _peerNickname = '';
  int _counter = 0;
  final Set<String> _seenOpIds = <String>{};

  // 跨端传歌状态
  String? _requestedTransferKey;
  String? _pendingRequestId;
  SongRef? _pendingRequestSong;

  String? _incomingTransferId;
  SongRef? _incomingTransferSong;
  Future<void>? _incomingPrepare;
  final List<List<int>> _pendingBinaryChunks = <List<int>>[];
  IOSink? _incomingSink;
  File? _incomingFile;
  int _incomingReceived = 0;
  int? _incomingExpectedBytes;
  RoomLink? _incomingLink;

  String? _outgoingTransferId;
  SongRef? _outgoingSong;
  RoomLink? _outgoingLink;
  StreamSubscription<List<int>>? _outgoingSub;
  int _outgoingSent = 0;

  StreamSubscription<List<int>>? _guestBinarySub;

  static Future<String> _defaultRelayTempDir() async {
    final dir = await getTemporaryDirectory();
    return dir.path;
  }

  String? _sessionId;
  int _sessionStartedAtMs = 0;
  String _sessionRole = 'guest';
  List<TogetherEventRecord> _events = <TogetherEventRecord>[];

  static Future<RoomHostServer> _defaultServerFactory({
    required String code,
    required String nickname,
    required String hostClientId,
    required int discoveryPort,
    required int preferredPort,
  }) async {
    return RoomHostServer(
      code: code,
      nickname: nickname,
      hostClientId: hostClientId,
      discoveryPort: discoveryPort,
      preferredPort: preferredPort,
    );
  }

  static String _randomRoomCode() {
    return (1000 + Random().nextInt(9000)).toString();
  }

  int _nowMs() => _now().millisecondsSinceEpoch;

  static String _normalizeNickname(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return '${Tk.togetherGuestPrefix}${1000 + Random().nextInt(9000)}';
    }
    return trimmed.length > 20 ? trimmed.substring(0, 20) : trimmed;
  }

  Future<void> _loadInitial() async {
    String nickname = '';
    List<TogetherSessionRecord> history = const <TogetherSessionRecord>[];
    try {
      nickname = await _identity.nickname();
      history = await _store.loadSessions();
    } catch (_) {
      // 本地存储不可用时保持默认值。
    }
    final cacheBytes = await _cacheStore.sizeBytes();
    if (!mounted) return;
    state = state.copyWith(
      nickname: state.nickname.isEmpty ? nickname : state.nickname,
      history: history,
      togetherCacheBytes: cacheBytes,
    );
  }

  /// 重新统计一起听缓存占用（只扫描 together_relay 目录）。
  Future<void> refreshTogetherCache() async {
    final bytes = await _cacheStore.sizeBytes();
    if (!mounted) return;
    state = state.copyWith(togetherCacheBytes: bytes);
  }

  /// 只清除一起听过程中产生的传歌缓存，不影响正常听歌缓存与离线下载。
  Future<void> clearTogetherCache() async {
    if (state.inRoom || state.busy) return;
    await _abortOutgoing(sendAbort: false);
    await _cleanupIncoming(deleteFile: true);
    sharedFiles.clear();
    await _cacheStore.clear();
    if (!mounted) return;
    state = state.copyWith(togetherCacheBytes: 0);
  }

  // ---------------------------------------------------------------------------
  // 对外：房主 / 成员入口
  // ---------------------------------------------------------------------------

  Future<void> hostRoom(String nickname) async {
    if (state.busy || state.inRoom) return;
    final name = _normalizeNickname(nickname);
    state = state.copyWith(
      phase: TogetherPhase.starting,
      error: null,
      clearError: true,
      nickname: name,
    );
    try {
      final clientId = await _identity.clientId();
      await _identity.saveNickname(name);
      final code = _codeGenerator();
      final server = await _serverFactory(
        code: code,
        nickname: name,
        hostClientId: clientId,
        discoveryPort: discoveryPort,
        preferredPort: servicePort,
      );
      final port = await server.start();
      if (!mounted) {
        await server.stop();
        return;
      }
      _server = server;
      _role = TogetherRole.host;
      _clientId = clientId;
      _selfNickname = name;

      final playerState = await _actions.readState();
      _bridge.resetBaseline(playerState);
      final initialPlayback = _playbackFromState(
        playerState,
        version: 1,
        actor: name,
      );
      _serverConnectionSub = server.connections.listen(_handleIncomingLink);

      _startSession(role: 'host');
      _appendEvent(
        TogetherEventRecord(atMs: _nowMs(), type: 'join', actor: name),
      );

      final address = server.localAddresses.isEmpty
          ? null
          : '${server.localAddresses.first}:$port';
      if (!mounted) return;
      state = state.copyWith(
        phase: TogetherPhase.hosting,
        role: TogetherRole.host,
        roomCode: code,
        selfId: clientId,
        nickname: name,
        members: <RoomMember>[
          RoomMember(
            clientId: clientId,
            nickname: name,
            isHost: true,
            joinedAtMs: _nowMs(),
          ),
        ],
        playback: initialPlayback,
        messages: const <RoomChatMessage>[],
        error: null,
        clearError: true,
        manualAddress: address,
        localAddresses: server.localAddresses,
        hasPeer: false,
      );
      unawaited(_actions.setRoomPlaybackMode(true));
    } catch (_) {
      await _cleanupHost();
      if (!mounted) return;
      state = state.copyWith(
        phase: TogetherPhase.error,
        role: null,
        clearRole: true,
        error: Tk.togetherErrorHostStart,
      );
    }
  }

  Future<void> joinRoom({
    required String code,
    required String nickname,
    String? manualHost,
    int? manualPort,
  }) async {
    if (state.busy || state.inRoom) return;
    final trimmed = code.trim();
    final name = _normalizeNickname(nickname);
    if (trimmed.isEmpty) {
      state = state.copyWith(
        phase: TogetherPhase.idle,
        error: Tk.togetherErrorNotFound,
      );
      return;
    }
    state = state.copyWith(
      phase: TogetherPhase.joining,
      error: null,
      clearError: true,
      nickname: name,
      roomCode: trimmed,
    );
    try {
      final clientId = await _identity.clientId();
      await _identity.saveNickname(name);

      DiscoveredRoom? found;
      if (manualHost != null && manualPort != null) {
        found = DiscoveredRoom(
          code: trimmed,
          host: manualHost,
          port: manualPort,
          nickname: '',
          hostClientId: '',
        );
      } else {
        found = await _connector.discover(trimmed);
      }
      if (found == null) {
        if (!mounted) return;
        state = state.copyWith(
          phase: TogetherPhase.idle,
          error: Tk.togetherErrorNotFound,
        );
        return;
      }

      _lastHostAddress = found.host;
      _lastHostPort = found.port;
      final link = await _connector.connect(
        host: found.host,
        port: found.port,
        code: trimmed,
      );
      if (!mounted) {
        await link.close();
        return;
      }
      _guestLink = link;
      _role = TogetherRole.guest;
      _clientId = clientId;
      _selfNickname = name;
      _peerNickname = found.nickname;
      final completer = Completer<void>();
      _joinCompleter = completer;
      _guestSub = link.messages.listen(
        _handleHostMessage,
        onDone: _handleGuestLinkClosed,
        onError: (_) => _handleGuestLinkClosed(),
      );
      _guestBinarySub = link.binaryMessages.listen(
        (chunk) => _handleIncomingBinary(chunk, from: link),
        onError: (_) {},
      );
      link.send(
        RoomProtocol.hello(code: trimmed, clientId: clientId, nickname: name),
      );
      await completer.future.timeout(
        const Duration(seconds: 6),
        onTimeout: () {},
      );
      if (!mounted) return;
      if (state.phase != TogetherPhase.connected) {
        final error = state.error ?? Tk.togetherErrorConnect;
        await _cleanupGuest();
        if (!mounted) return;
        state = state.copyWith(
          phase: TogetherPhase.idle,
          error: error,
          clearRole: true,
          role: null,
          clearRoomCode: true,
          roomCode: '',
        );
      }
    } catch (_) {
      await _cleanupGuest();
      if (!mounted) return;
      state = state.copyWith(
        phase: TogetherPhase.idle,
        role: null,
        clearRole: true,
        clearRoomCode: true,
        roomCode: '',
        error: Tk.togetherErrorConnect,
      );
    }
  }

  Future<void> leaveRoom() async {
    if (state.phase == TogetherPhase.idle) return;
    await _abortOutgoing(sendAbort: true);
    await _cleanupIncoming(deleteFile: true);
    _resetTransferState();
    if (_role == TogetherRole.guest) {
      final link = _guestLink;
      if (link != null) {
        link.send(RoomProtocol.leave());
        await link.close();
      }
      await _cleanupGuest();
    } else {
      final peer = _activePeer;
      if (peer != null) {
        peer.link.send(RoomProtocol.leave());
        await peer.link.close();
      }
      await _cleanupHost();
    }
    await _finishSession();
    await _clearRelayFiles();
    unawaited(_actions.setRoomPlaybackMode(false));
    if (!mounted) return;
    final history = await _store.loadSessions();
    if (!mounted) return;
    state = state.copyWith(
      phase: TogetherPhase.idle,
      role: null,
      clearRole: true,
      roomCode: '',
      clearRoomCode: true,
      selfId: '',
      members: const <RoomMember>[],
      playback: const RoomPlaybackState(),
      clearPlayback: true,
      messages: const <RoomChatMessage>[],
      error: null,
      clearError: true,
      manualAddress: null,
      clearManualAddress: true,
      localAddresses: const <String>[],
      clockOffsetMs: 0,
      hasPeer: false,
      transfer: null,
      clearTransfer: true,
      togetherCacheBytes: 0,
      history: history,
    );
  }

  void clearError() {
    if (state.error == null) return;
    state = state.copyWith(error: null, clearError: true);
  }

  /// 由 Riverpod 监听播放器状态变化时调用。
  void onPlayerState(PlayerState playerState) {
    _bridge.onPlayerState(playerState);
    if (!mounted) return;
    if (_role != TogetherRole.host ||
        state.phase != TogetherPhase.hosting ||
        !state.hasPeer) {
      return;
    }
    if (playerState.error == null ||
        playerState.isPlaying ||
        playerState.currentSong == null) {
      return;
    }
    final song = SongRef.fromSong(playerState.currentSong!);
    final current = state.playback.song;
    if (current != null && current.sameTrack(song)) {
      _requestTransferFor(song);
    }
  }

  // ---------------------------------------------------------------------------
  // 聊天
  // ---------------------------------------------------------------------------

  void sendChat(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return;
    final capped = text.length > 500 ? text.substring(0, 500) : text;
    final nowMs = _nowMs();
    final id = '${_clientId}_${nowMs}_${_counter++}';
    if (_role == TogetherRole.host && state.phase == TogetherPhase.hosting) {
      final message = RoomChatMessage(
        id: id,
        fromId: _clientId,
        nickname: _selfNickname,
        text: capped,
        sentAtMs: nowMs,
      );
      _appendMessage(message);
      _appendEvent(
        TogetherEventRecord(
          atMs: nowMs,
          type: 'chat',
          actor: _selfNickname,
          detail: capped,
        ),
      );
      _sendToGuest(RoomProtocol.chat(message));
    } else if (_role == TogetherRole.guest &&
        state.phase == TogetherPhase.connected) {
      final link = _guestLink;
      if (link == null) return;
      final message = RoomChatMessage(
        id: id,
        fromId: _clientId,
        nickname: _selfNickname,
        text: capped,
        sentAtMs: nowMs,
      );
      link.send(RoomProtocol.chat(message));
    }
  }

  // ---------------------------------------------------------------------------
  // 房主：接入、控制请求、聊天与系统提示
  // ---------------------------------------------------------------------------

  void _handleIncomingLink(RoomLink link) {
    final peer = _HostPeer(link);
    _hostPeers[link] = peer;
    peer.subscription = link.messages.listen(
      (message) => _handleHostPeerMessage(peer, message),
      onDone: () => _handleHostPeerClosed(peer),
      onError: (_) => _handleHostPeerClosed(peer),
    );
    peer.binarySubscription = link.binaryMessages.listen(
      (chunk) => _handleIncomingBinary(chunk, from: link),
      onError: (_) {},
    );
  }

  _HostPeer? get _activePeer {
    for (final peer in _hostPeers.values) {
      if (peer.identified) return peer;
    }
    return null;
  }

  void _handleHostPeerMessage(_HostPeer peer, Map<String, dynamic> message) {
    if (!mounted || _role != TogetherRole.host) return;
    if (!peer.identified) {
      _handleHostHello(peer, message);
      return;
    }
    final type = RoomProtocol.typeOf(message);
    switch (type) {
      case RoomProtocol.typeControl:
        unawaited(_handleHostControl(peer, message));
      case RoomProtocol.typeChat:
        _handleHostChat(peer, message);
      case RoomProtocol.typeLeave:
        unawaited(_handleHostPeerLeft(peer));
      case RoomProtocol.typePing:
        final t0 = message['t0'];
        peer.link.send(RoomProtocol.pong(t0 is num ? t0.toInt() : 0, _nowMs()));
      case RoomProtocol.typeTransferRequest:
      case RoomProtocol.typeTransferBegin:
      case RoomProtocol.typeTransferEnd:
      case RoomProtocol.typeTransferAbort:
      case RoomProtocol.typeTransferUnavailable:
        _handleTransferMessage(peer.link, message);
      default:
        break;
    }
  }

  void _handleHostHello(_HostPeer peer, Map<String, dynamic> message) {
    if (RoomProtocol.typeOf(message) != RoomProtocol.typeHello ||
        !RoomProtocol.isSupportedVersion(message)) {
      peer.link.send(RoomProtocol.reject(RoomProtocol.rejectVersion));
      unawaited(_closePeer(peer));
      return;
    }
    final code = message['code']?.toString() ?? '';
    if (code != state.roomCode) {
      peer.link.send(RoomProtocol.reject(RoomProtocol.rejectCode));
      unawaited(_closePeer(peer));
      return;
    }
    final clientId = message['clientId']?.toString() ?? '';
    final nickname = message['nickname']?.toString().trim() ?? '';
    if (clientId.isEmpty || nickname.isEmpty) {
      peer.link.send(RoomProtocol.reject(RoomProtocol.rejectBadHello));
      unawaited(_closePeer(peer));
      return;
    }
    final currentGuest = _activePeer;
    if (currentGuest != null && currentGuest.clientId != clientId) {
      peer.link.send(RoomProtocol.reject(RoomProtocol.rejectFull));
      unawaited(_closePeer(peer));
      return;
    }
    if (currentGuest != null && currentGuest.clientId == clientId) {
      // 同一 clientId 重连：替换旧连接。
      unawaited(_closePeer(currentGuest));
    }

    peer.identified = true;
    peer.clientId = clientId;
    peer.nickname = nickname;
    _peerNickname = nickname;

    final guestMember = RoomMember(
      clientId: clientId,
      nickname: nickname,
      isHost: false,
      joinedAtMs: _nowMs(),
    );
    final members = <RoomMember>[
      ...state.members.where((member) => member.isHost),
      guestMember,
    ];
    state = state.copyWith(members: members, hasPeer: true);

    peer.link.send(
      RoomProtocol.welcome(
        code: state.roomCode,
        playback: state.playback,
        members: members,
        recentMessages: _recentMessages(),
      ),
    );
    _emitSystem(
      '$nickname ${Tk.togetherSystemJoined}',
      broadcast: true,
      appendLocal: true,
    );
    _broadcastState();
    _appendEvent(
      TogetherEventRecord(atMs: _nowMs(), type: 'join', actor: nickname),
    );
  }

  Future<void> _handleHostControl(
    _HostPeer peer,
    Map<String, dynamic> message,
  ) async {
    final opId = message['opId']?.toString() ?? '';
    if (opId.isNotEmpty) {
      if (_seenOpIds.contains(opId)) return;
      _seenOpIds.add(opId);
      if (_seenOpIds.length > 120) {
        _seenOpIds.remove(_seenOpIds.first);
      }
    }
    final request = TogetherControlRequest.fromJson(message);
    if (request == null) return;
    final actor = peer.nickname;
    _bridge.beginSuppress();
    try {
      await _applyRequestToLocalPlayer(request);
    } catch (_) {
      // 本机无法执行（例如取流失败）时仍广播当前状态，让双方保持一致。
    } finally {
      _bridge.endSuppress();
    }
    if (!mounted) return;
    final playerState = await _actions.readState();
    _bridge.resetBaseline(playerState);
    if (!mounted) return;
    final failedPlaySong =
        playerState.error != null &&
        !playerState.isPlaying &&
        request.op == TogetherControlOp.playSong &&
        request.song != null;
    final playback = failedPlaySong
        ? RoomPlaybackState(
            version: state.playback.version + 1,
            song: request.song,
            playing: request.playing ?? true,
            positionMs: request.positionMs ?? 0,
            updatedAtMs: _nowMs(),
            actor: actor,
          )
        : _playbackFromState(
            playerState,
            version: state.playback.version + 1,
            actor: actor,
          );
    state = state.copyWith(playback: playback);
    _onRoomSongChanged(playback.song);
    _broadcastState();
    _recordControlEvent(request, actor, playback: playback);
    final text = _systemTextForRequest(request, actor, playback);
    if (text != null) {
      _emitSystem(text, broadcast: true, appendLocal: true);
    }
    if (failedPlaySong) {
      _onRemotePlayFailed(request.song!);
    }
  }

  Future<void> _applyRequestToLocalPlayer(
    TogetherControlRequest request,
  ) async {
    switch (request.op) {
      case TogetherControlOp.play:
        await _actions.play();
      case TogetherControlOp.pause:
        await _actions.pause();
      case TogetherControlOp.seek:
        await _actions.seek(Duration(milliseconds: request.positionMs ?? 0));
      case TogetherControlOp.next:
        await _actions.skipToNext();
      case TogetherControlOp.previous:
        await _actions.skipToPrevious();
      case TogetherControlOp.playSong:
        final song = request.song?.toSong();
        if (song == null) return;
        await _actions.playSong(song);
        final positionMs = request.positionMs ?? 0;
        if (positionMs > 0) {
          await _actions.seek(Duration(milliseconds: positionMs));
        }
        if (request.playing == false) {
          await _actions.pause();
        } else {
          await _actions.play();
        }
    }
  }

  void _handleHostChat(_HostPeer peer, Map<String, dynamic> message) {
    final raw = message['text']?.toString() ?? '';
    final text = raw.trim();
    if (text.isEmpty) return;
    final capped = text.length > 500 ? text.substring(0, 500) : text;
    final id = message['id']?.toString() ?? '${peer.clientId}_${_nowMs()}';
    final chat = RoomChatMessage(
      id: id,
      fromId: peer.clientId,
      nickname: peer.nickname,
      text: capped,
      sentAtMs: _nowMs(),
    );
    _appendMessage(chat);
    _appendEvent(
      TogetherEventRecord(
        atMs: chat.sentAtMs,
        type: 'chat',
        actor: chat.nickname,
        detail: chat.text,
      ),
    );
    _sendToGuest(RoomProtocol.chat(chat));
  }

  Future<void> _handleHostPeerLeft(_HostPeer peer) async {
    peer.link.send(RoomProtocol.leave());
    await _handleHostPeerClosed(peer);
  }

  Future<void> _handleHostPeerClosed(_HostPeer peer) async {
    if (!_hostPeers.containsKey(peer.link)) return;
    final wasIdentified = peer.identified;
    _hostPeers.remove(peer.link);
    await _closePeer(peer, closeLink: false);
    if (_outgoingLink == peer.link) {
      await _abortOutgoing(sendAbort: false);
    }
    if (_incomingLink == peer.link) {
      await _cleanupIncoming(deleteFile: true);
      _pendingRequestId = null;
      _pendingRequestSong = null;
      if (mounted && state.transfer != null) {
        state = state.copyWith(transfer: null, clearTransfer: true);
      }
    }
    if (!mounted || !wasIdentified || _role != TogetherRole.host) return;
    final guestStillThere = _hostPeers.values.any(
      (item) => item.identified && item.clientId == peer.clientId,
    );
    if (guestStillThere) return;
    final nickname = peer.nickname;
    _peerNickname = '';
    final hostMember = state.members.where((member) => member.isHost).toList();
    state = state.copyWith(members: hostMember, hasPeer: false);
    _emitSystem(
      '$nickname ${Tk.togetherSystemLeft}',
      broadcast: false,
      appendLocal: true,
    );
    _appendEvent(
      TogetherEventRecord(atMs: _nowMs(), type: 'leave', actor: nickname),
    );
  }

  Future<void> _closePeer(_HostPeer peer, {bool closeLink = true}) async {
    await peer.subscription?.cancel();
    peer.subscription = null;
    await peer.binarySubscription?.cancel();
    peer.binarySubscription = null;
    if (closeLink) {
      await peer.link.close();
    }
    _hostPeers.remove(peer.link);
  }

  void _broadcastState() {
    final peer = _activePeer;
    if (peer == null) return;
    peer.link.send(
      RoomProtocol.state(playback: state.playback, members: state.members),
    );
  }

  void _sendToGuest(Map<String, dynamic> message) {
    final peer = _activePeer;
    peer?.link.send(message);
  }

  void _emitSystem(
    String text, {
    required bool broadcast,
    required bool appendLocal,
  }) {
    final nowMs = _nowMs();
    final id = 'sys_${nowMs}_${_counter++}';
    if (appendLocal) {
      _appendMessage(
        RoomChatMessage(
          id: id,
          fromId: 'system',
          nickname: '',
          text: text,
          sentAtMs: nowMs,
          isSystem: true,
        ),
      );
    }
    if (broadcast) {
      _sendToGuest(RoomProtocol.system(id: id, text: text, sentAtMs: nowMs));
    }
  }

  // ---------------------------------------------------------------------------
  // 本地播放器操作 → 房间
  // ---------------------------------------------------------------------------

  void _onLocalControl(TogetherControlRequest request) {
    if (_role == TogetherRole.host) {
      unawaited(_handleHostLocalControl(request));
    } else if (_role == TogetherRole.guest &&
        state.phase == TogetherPhase.connected) {
      final link = _guestLink;
      if (link == null) return;
      final opId = '${_clientId}_${_nowMs()}_${_counter++}';
      link.send(RoomProtocol.control(opId: opId, request: request));
    }
  }

  Future<void> _handleHostLocalControl(TogetherControlRequest request) async {
    if (!mounted || _role != TogetherRole.host || _server == null) return;
    final playerState = await _actions.readState();
    if (!mounted) return;
    final playback = _playbackFromState(
      playerState,
      version: state.playback.version + 1,
      actor: _selfNickname,
    );
    state = state.copyWith(playback: playback);
    _onRoomSongChanged(playback.song);
    _broadcastState();
    _recordControlEvent(request, _selfNickname, playback: playback);
    final text = _systemTextForRequest(request, _selfNickname, playback);
    if (text != null) {
      _emitSystem(text, broadcast: true, appendLocal: true);
    }
  }

  // ---------------------------------------------------------------------------
  // 成员：接收房主消息
  // ---------------------------------------------------------------------------

  void _handleHostMessage(Map<String, dynamic> message) {
    if (!mounted) return;
    _lastHostMessageAtMs = _nowMs();
    final type = RoomProtocol.typeOf(message);
    switch (type) {
      case RoomProtocol.typeWelcome:
        _handleGuestWelcome(message);
      case RoomProtocol.typeReject:
        _handleGuestReject(message);
      case RoomProtocol.typeState:
        _handleGuestState(message);
      case RoomProtocol.typeChat:
      case RoomProtocol.typeSystem:
        _handleGuestChat(message);
      case RoomProtocol.typePong:
        _handleGuestPong(message);
      case RoomProtocol.typeLeave:
        unawaited(_handleHostEndedRoom());
      case RoomProtocol.typeError:
        state = state.copyWith(
          error: message['message']?.toString() ?? Tk.togetherErrorGeneric,
        );
      case RoomProtocol.typeTransferRequest:
      case RoomProtocol.typeTransferBegin:
      case RoomProtocol.typeTransferEnd:
      case RoomProtocol.typeTransferAbort:
      case RoomProtocol.typeTransferUnavailable:
        final link = _guestLink;
        if (link != null) _handleTransferMessage(link, message);
      default:
        break;
    }
  }

  void _handleGuestWelcome(Map<String, dynamic> message) {
    if (state.phase != TogetherPhase.joining &&
        state.phase != TogetherPhase.connected) {
      return;
    }
    final members = RoomProtocol.parseMembers(message['members']);
    final playback = RoomProtocol.parsePlayback(message['playback']);
    final messages = RoomProtocol.parseMessages(message['messages']);
    final host = members.where((member) => member.isHost).firstOrNull;
    if (host != null) _peerNickname = host.nickname;
    final wasJoining = state.phase == TogetherPhase.joining;
    _welcomeCount++;
    state = state.copyWith(
      phase: TogetherPhase.connected,
      role: TogetherRole.guest,
      roomCode: message['code']?.toString() ?? state.roomCode,
      selfId: _clientId,
      nickname: _selfNickname,
      members: members,
      playback: playback,
      messages: messages,
      hasPeer: true,
      error: null,
      clearError: true,
    );
    unawaited(_actions.setRoomPlaybackMode(true));
    if (wasJoining) {
      _startSession(role: 'guest');
      _appendEvent(
        TogetherEventRecord(atMs: _nowMs(), type: 'join', actor: _selfNickname),
      );
      _startPing();
      _startPreloadTimer();
    }
    unawaited(_syncBaselineAndApply(playback));
    final completer = _joinCompleter;
    _joinCompleter = null;
    if (completer != null && !completer.isCompleted) {
      completer.complete();
    }
  }

  Future<void> _syncBaselineAndApply(RoomPlaybackState playback) async {
    try {
      final local = await _actions.readState();
      _bridge.resetBaseline(local);
    } catch (_) {
      // 忽略，applyRemote 会重新读取状态。
    }
    if (!mounted) return;
    if (playback.song != null) {
      await _bridge.applyRemote(playback, clockOffsetMs: state.clockOffsetMs);
    }
  }

  void _handleGuestReject(Map<String, dynamic> message) {
    final reason = message['reason']?.toString() ?? '';
    final text = switch (reason) {
      RoomProtocol.rejectFull => Tk.togetherErrorRejectedFull,
      RoomProtocol.rejectVersion => Tk.togetherErrorRejectedVersion,
      RoomProtocol.rejectCode => Tk.togetherErrorRejectedCode,
      _ => Tk.togetherErrorConnect,
    };
    state = state.copyWith(error: text);
    final completer = _joinCompleter;
    _joinCompleter = null;
    if (completer != null && !completer.isCompleted) {
      completer.complete();
    }
  }

  void _handleGuestState(Map<String, dynamic> message) {
    if (state.phase != TogetherPhase.connected) return;
    final playback = RoomProtocol.parsePlayback(message['playback']);
    final members = RoomProtocol.parseMembers(message['members']);
    final previous = state.playback;
    if (playback.version < previous.version) return;
    state = state.copyWith(
      playback: playback,
      members: members.isEmpty ? state.members : members,
      hasPeer: members.any((member) => !member.isHost),
    );
    if (!_sameSongRef(previous.song, playback.song)) {
      _onRoomSongChanged(playback.song);
    }
    if (playback.version > previous.version) {
      final event = _inferEvent(previous, playback);
      if (event != null) _appendEvent(event);
      unawaited(
        _bridge.applyRemote(playback, clockOffsetMs: state.clockOffsetMs),
      );
    }
  }

  void _handleGuestChat(Map<String, dynamic> message) {
    final chat = RoomChatMessage.fromJson(message);
    if (chat == null) return;
    if (_appendMessage(chat) && !chat.isSystem) {
      _appendEvent(
        TogetherEventRecord(
          atMs: chat.sentAtMs,
          type: 'chat',
          actor: chat.nickname,
          detail: chat.text,
        ),
      );
    }
  }

  void _handleGuestPong(Map<String, dynamic> message) {
    final t0 = message['t0'];
    final t1 = message['t1'];
    if (t0 is! num || t1 is! num) return;
    if (_pendingPingT0 != null && _pendingPingT0 != t0.toInt()) return;
    final t2 = _nowMs();
    final rtt = t2 - t0.toInt();
    if (rtt < 0) return;
    if (rtt <= _bestRttMs + 80) {
      if (rtt < _bestRttMs) _bestRttMs = rtt;
      final nextOffset = t1.toInt() + rtt ~/ 2 - t2;
      // 几十毫秒内的对时抖动不触发整页重建（房间页订阅了完整状态）。
      final changed = (nextOffset - _clockOffsetMs).abs() >= 20;
      _clockOffsetMs = nextOffset;
      if (mounted && changed) {
        state = state.copyWith(clockOffsetMs: _clockOffsetMs);
      }
    }
  }

  void _startPing() {
    _pingTimer?.cancel();
    _bestRttMs = 1 << 30;
    _sendPing();
    _pingTimer = Timer.periodic(const Duration(seconds: 5), (_) => _sendPing());
    _startLivenessWatch();
  }

  /// 15 秒没收到房主的任何消息就判定掉线（TCP 半开时连接不会自己报错）。
  void _startLivenessWatch() {
    _livenessTimer?.cancel();
    _lastHostMessageAtMs = _nowMs();
    _livenessTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!mounted || state.phase != TogetherPhase.connected) return;
      if (_reconnecting) return;
      if (_nowMs() - _lastHostMessageAtMs > 15000) {
        _handleGuestLinkClosed();
      }
    });
  }

  void _sendPing() {
    final link = _guestLink;
    if (link == null) return;
    final t0 = _nowMs();
    _pendingPingT0 = t0;
    link.send(RoomProtocol.ping(t0));
  }

  /// 离当前歌曲结束还有这么久时，提前向房主要下一首的音频。
  static const int prefetchLeadMs = 10000;

  void _startPreloadTimer() {
    _preloadTimer?.cancel();
    _preloadTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => _maybePrefetchNext(),
    );
  }

  void _maybePrefetchNext() {
    if (_role != TogetherRole.guest || state.phase != TogetherPhase.connected) {
      return;
    }
    final playback = state.playback;
    final song = playback.song;
    final next = playback.nextSong;
    if (song == null || next == null || !playback.playing) return;
    if (song.sameTrack(next)) return;
    final key = '${next.platform}:${next.id}';
    if (_prefetchedKeys.contains(key)) return;
    final durationMs = song.durationMs;
    if (durationMs <= 0) return;
    final positionMs = playback.expectedPositionMs(
      localNowMs: _nowMs(),
      clockOffsetMs: state.clockOffsetMs,
    );
    if (durationMs - positionMs > prefetchLeadMs) return;
    if (_pendingRequestId != null ||
        _incomingSink != null ||
        _incomingTransferId != null) {
      return;
    }
    _requestTransferFor(next, prefetch: true);
  }

  void _handleGuestLinkClosed() {
    if (!mounted) return;
    if (state.phase == TogetherPhase.connected) {
      if (_reconnecting) return;
      unawaited(_reconnectGuest());
      return;
    }
    if (state.phase == TogetherPhase.joining) {
      final completer = _joinCompleter;
      _joinCompleter = null;
      if (completer != null && !completer.isCompleted) {
        completer.complete();
      }
    }
  }

  /// 成员掉线后自动重连：退避 0.5s / 1s / 2s 重试，用同一个 clientId 重新 hello。
  ///
  /// 房主端同 clientId 的 hello 会替换旧连接，所以重连后仍算同一位成员；
  /// 三次都失败才按「房主结束房间」收尾。
  Future<void> _reconnectGuest() async {
    final host = _lastHostAddress;
    final port = _lastHostPort;
    if (host == null || port == null) {
      await _handleHostEndedRoom();
      return;
    }
    _reconnecting = true;
    var reconnected = false;
    try {
      // 断线期间没传完的音频作废。
      await _abortOutgoing(sendAbort: false);
      await _cleanupIncoming(deleteFile: true);
      _resetTransferState();
      await _guestSub?.cancel();
      _guestSub = null;
      await _guestBinarySub?.cancel();
      _guestBinarySub = null;
      final oldLink = _guestLink;
      _guestLink = null;
      if (oldLink != null) {
        try {
          await oldLink.close();
        } catch (_) {
          // 旧连接已断，忽略。
        }
      }
      const delays = <Duration>[
        Duration(milliseconds: 500),
        Duration(seconds: 1),
        Duration(seconds: 2),
      ];
      for (final delay in delays) {
        await Future<void>.delayed(delay);
        if (!mounted || state.phase != TogetherPhase.connected) break;
        try {
          final link = await _connector.connect(
            host: host,
            port: port,
            code: state.roomCode,
          );
          if (!mounted || state.phase != TogetherPhase.connected) {
            await link.close();
            break;
          }
          final before = _welcomeCount;
          _guestLink = link;
          final completer = Completer<void>();
          _joinCompleter = completer;
          _guestSub = link.messages.listen(
            _handleHostMessage,
            onDone: _handleGuestLinkClosed,
            onError: (_) => _handleGuestLinkClosed(),
          );
          _guestBinarySub = link.binaryMessages.listen(
            (chunk) => _handleIncomingBinary(chunk, from: link),
            onError: (_) {},
          );
          link.send(
            RoomProtocol.hello(
              code: state.roomCode,
              clientId: _clientId,
              nickname: _selfNickname,
            ),
          );
          await completer.future.timeout(
            const Duration(seconds: 4),
            onTimeout: () {},
          );
          if (_welcomeCount > before && mounted && _guestLink == link) {
            reconnected = true;
            break;
          }
          // 这次握手没成功：清掉这条连接，等下一次退避。
          await _guestSub?.cancel();
          _guestSub = null;
          await _guestBinarySub?.cancel();
          _guestBinarySub = null;
          if (_guestLink == link) _guestLink = null;
          try {
            await link.close();
          } catch (_) {
            // 已关闭忽略。
          }
          _joinCompleter = null;
        } catch (_) {
          // 连接被拒绝/超时：等下一次退避。
        }
      }
    } finally {
      _reconnecting = false;
    }
    if (reconnected) return;
    if (!mounted || state.phase != TogetherPhase.connected) return;
    await _handleHostEndedRoom();
  }

  Future<void> _handleHostEndedRoom() async {
    if (!mounted) return;
    if (state.phase != TogetherPhase.connected) return;
    await _abortOutgoing(sendAbort: false);
    await _cleanupIncoming(deleteFile: true);
    _resetTransferState();
    await _cleanupGuest();
    await _finishSession();
    await _clearRelayFiles();
    unawaited(_actions.setRoomPlaybackMode(false));
    if (!mounted) return;
    final history = await _store.loadSessions();
    if (!mounted) return;
    state = state.copyWith(
      phase: TogetherPhase.idle,
      role: null,
      clearRole: true,
      roomCode: '',
      clearRoomCode: true,
      members: const <RoomMember>[],
      messages: const <RoomChatMessage>[],
      playback: const RoomPlaybackState(),
      clearPlayback: true,
      error: Tk.togetherErrorDisconnected,
      manualAddress: null,
      clearManualAddress: true,
      localAddresses: const <String>[],
      clockOffsetMs: 0,
      hasPeer: false,
      transfer: null,
      clearTransfer: true,
      togetherCacheBytes: 0,
      history: history,
    );
  }

  // ---------------------------------------------------------------------------
  // 播放状态构造与事件记录
  // ---------------------------------------------------------------------------

  RoomPlaybackState _playbackFromState(
    PlayerState playerState, {
    required int version,
    required String actor,
  }) {
    final song = playerState.currentSong;
    return RoomPlaybackState(
      version: version,
      song: song == null ? null : SongRef.fromSong(song),
      nextSong: _nextSongOf(playerState),
      playing: playerState.isPlaying,
      positionMs: playerState.position.inMilliseconds,
      updatedAtMs: _nowMs(),
      actor: actor,
    );
  }

  /// 房主的下一首：随机播放无法预知、单曲循环还是同一首，这两种情况不预取。
  SongRef? _nextSongOf(PlayerState playerState) {
    final list = playerState.playlist;
    final index = playerState.currentIndex;
    if (list.isEmpty || index < 0 || index >= list.length) return null;
    if (playerState.isShuffle || playerState.repeatMode == RepeatMode.one) {
      return null;
    }
    if (index + 1 < list.length) return SongRef.fromSong(list[index + 1]);
    if (playerState.repeatMode == RepeatMode.all) {
      return SongRef.fromSong(list.first);
    }
    return null;
  }

  TogetherEventRecord? _inferEvent(
    RoomPlaybackState previous,
    RoomPlaybackState next,
  ) {
    final actor = next.actor ?? _peerNickname;
    if (!_sameSongRef(previous.song, next.song)) {
      final song = next.song;
      if (song == null) return null;
      return TogetherEventRecord(
        atMs: _nowMs(),
        type: 'playSong',
        actor: actor,
        detail: song.name,
      );
    }
    if (previous.playing != next.playing) {
      return TogetherEventRecord(
        atMs: _nowMs(),
        type: next.playing ? 'play' : 'pause',
        actor: actor,
      );
    }
    if ((previous.positionMs - next.positionMs).abs() > 2000) {
      return TogetherEventRecord(
        atMs: _nowMs(),
        type: 'seek',
        actor: actor,
        positionMs: next.positionMs,
      );
    }
    return null;
  }

  void _recordControlEvent(
    TogetherControlRequest request,
    String actor, {
    RoomPlaybackState? playback,
  }) {
    final atMs = _nowMs();
    switch (request.op) {
      case TogetherControlOp.playSong:
        _appendEvent(
          TogetherEventRecord(
            atMs: atMs,
            type: 'playSong',
            actor: actor,
            detail: request.song?.name ?? playback?.song?.name ?? '',
          ),
        );
      case TogetherControlOp.seek:
        _appendEvent(
          TogetherEventRecord(
            atMs: atMs,
            type: 'seek',
            actor: actor,
            positionMs: request.positionMs ?? playback?.positionMs,
          ),
        );
      case TogetherControlOp.next:
        _appendEvent(
          TogetherEventRecord(atMs: atMs, type: 'next', actor: actor),
        );
      case TogetherControlOp.previous:
        _appendEvent(
          TogetherEventRecord(atMs: atMs, type: 'previous', actor: actor),
        );
      case TogetherControlOp.play:
        _appendEvent(
          TogetherEventRecord(atMs: atMs, type: 'play', actor: actor),
        );
      case TogetherControlOp.pause:
        _appendEvent(
          TogetherEventRecord(atMs: atMs, type: 'pause', actor: actor),
        );
    }
  }

  String? _systemTextForRequest(
    TogetherControlRequest request,
    String actor,
    RoomPlaybackState playback,
  ) {
    switch (request.op) {
      case TogetherControlOp.playSong:
        final name = request.song?.name ?? playback.song?.name ?? '';
        if (name.isEmpty) return null;
        return '$actor ${Tk.togetherSystemPlaySong}《$name》';
      case TogetherControlOp.next:
        return '$actor ${Tk.togetherSystemNext}';
      case TogetherControlOp.previous:
        return '$actor ${Tk.togetherSystemPrevious}';
      case TogetherControlOp.seek:
        final ms = request.positionMs ?? playback.positionMs;
        return '$actor ${Tk.togetherSystemSeek} ${_formatPosition(ms)}';
      case TogetherControlOp.play:
        return '$actor ${Tk.togetherSystemPlay}';
      case TogetherControlOp.pause:
        return '$actor ${Tk.togetherSystemPause}';
    }
  }

  static String _formatPosition(int ms) {
    final totalSeconds = ms < 0 ? 0 : ms ~/ 1000;
    final minutes = totalSeconds ~/ 60;
    final seconds = totalSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  static bool _sameSongRef(SongRef? a, SongRef? b) {
    if (a == null || b == null) return a == null && b == null;
    return a.sameTrack(b);
  }

  // ---------------------------------------------------------------------------
  // 消息列表与会话记录
  // ---------------------------------------------------------------------------

  List<RoomChatMessage> _recentMessages() {
    final messages = state.messages;
    if (messages.length <= 50) return messages;
    return messages.sublist(messages.length - 50);
  }

  bool _appendMessage(RoomChatMessage message) {
    if (state.messages.any((item) => item.id == message.id)) return false;
    final next = <RoomChatMessage>[...state.messages, message];
    if (next.length > 200) {
      next.removeRange(0, next.length - 200);
    }
    state = state.copyWith(messages: next);
    return true;
  }

  void _startSession({required String role}) {
    _sessionId = '${_nowMs()}_${state.roomCode}';
    _sessionStartedAtMs = _nowMs();
    _sessionRole = role;
    _events = <TogetherEventRecord>[];
    _peerNickname = state.peer?.nickname ?? _peerNickname;
  }

  void _appendEvent(TogetherEventRecord event) {
    _events.add(event);
    unawaited(_persistSession());
  }

  Future<void> _persistSession() async {
    final id = _sessionId;
    if (id == null) return;
    final record = TogetherSessionRecord(
      id: id,
      roomCode: state.roomCode,
      role: _sessionRole,
      selfNickname: _selfNickname,
      peerNickname: _peerNickname,
      startedAtMs: _sessionStartedAtMs,
      endedAtMs: _nowMs(),
      events: List<TogetherEventRecord>.unmodifiable(_events),
    );
    try {
      await _store.saveSession(record);
    } catch (_) {
      // 写入失败不打断一起听。
    }
  }

  Future<void> _finishSession() async {
    if (_sessionId == null) return;
    await _persistSession();
    _sessionId = null;
    _events = <TogetherEventRecord>[];
  }

  // ---------------------------------------------------------------------------
  // 跨端传歌：一方无法播放当前歌曲时，由能播放的一方经房间连接分片传过来
  // ---------------------------------------------------------------------------

  RoomLink? get _peerLink {
    if (_role == TogetherRole.host) return _activePeer?.link;
    if (_role == TogetherRole.guest && state.phase == TogetherPhase.connected) {
      return _guestLink;
    }
    return null;
  }

  void _handleTransferMessage(RoomLink link, Map<String, dynamic> message) {
    final type = RoomProtocol.typeOf(message);
    switch (type) {
      case RoomProtocol.typeTransferRequest:
        unawaited(_handleTransferRequest(link, message));
      case RoomProtocol.typeTransferBegin:
        unawaited(_handleTransferBegin(link, message));
      case RoomProtocol.typeTransferEnd:
        unawaited(_handleTransferEnd(link, message));
      case RoomProtocol.typeTransferAbort:
        unawaited(_handleTransferAbort(link, message));
      case RoomProtocol.typeTransferUnavailable:
        _handleTransferUnavailable(link, message);
      default:
        break;
    }
  }

  void _onRemotePlayFailed(SongRef song) {
    if (!mounted) return;
    if (state.phase != TogetherPhase.hosting &&
        state.phase != TogetherPhase.connected) {
      return;
    }
    final current = state.playback.song;
    if (current == null || !current.sameTrack(song)) return;
    _requestTransferFor(song);
  }

  void _requestTransferFor(SongRef song, {bool prefetch = false}) {
    if (!mounted) return;
    final link = _peerLink;
    if (link == null) return;
    final key = '${song.platform}:${song.id}';
    if (_requestedTransferKey == key) return;
    if (prefetch && _prefetchedKeys.contains(key)) return;
    if (_pendingRequestId != null || _incomingSink != null) return;
    _requestedTransferKey = key;
    _pendingRequestPrefetch = prefetch;
    final transferId = 'req_${_clientId}_${_nowMs()}_${_counter++}';
    _pendingRequestId = transferId;
    _pendingRequestSong = song;
    state = state.copyWith(
      transfer: TogetherTransfer(
        transferId: transferId,
        song: song,
        sending: false,
        waiting: true,
      ),
    );
    link.send(
      RoomProtocol.transferRequest(
        transferId: transferId,
        song: song,
        prefetch: prefetch,
      ),
    );
  }

  Future<void> _handleTransferRequest(
    RoomLink link,
    Map<String, dynamic> message,
  ) async {
    final transferId = message['transferId']?.toString() ?? '';
    final song = SongRef.fromJson(message['song']);
    if (transferId.isEmpty || song == null) return;
    final prefetch = message['prefetch'] == true;
    final current = state.playback.song;
    final isCurrent = current != null && current.sameTrack(song);
    final next = state.playback.nextSong;
    final isNext = prefetch && next != null && next.sameTrack(song);
    if (!isCurrent && !isNext) {
      link.send(
        RoomProtocol.transferUnavailable(transferId: transferId, song: song),
      );
      return;
    }
    await _startOutgoingTransfer(link, transferId, song);
  }

  Future<void> _startOutgoingTransfer(
    RoomLink link,
    String transferId,
    SongRef song,
  ) async {
    await _abortOutgoing(sendAbort: true);
    _outgoingTransferId = transferId;
    _outgoingSong = song;
    _outgoingLink = link;
    _outgoingSent = 0;
    if (!mounted) return;
    state = state.copyWith(
      transfer: TogetherTransfer(
        transferId: transferId,
        song: song,
        sending: true,
      ),
    );
    final source = await _relaySource.open(song);
    if (!mounted || _outgoingTransferId != transferId) return;
    if (source == null) {
      link.send(
        RoomProtocol.transferUnavailable(transferId: transferId, song: song),
      );
      _outgoingTransferId = null;
      _outgoingSong = null;
      _outgoingLink = null;
      if (state.transfer?.transferId == transferId) {
        state = state.copyWith(transfer: null, clearTransfer: true);
      }
      _appendLocalSystem(Tk.togetherTransferUnavailable(song.name));
      return;
    }
    final total = source.totalBytes;
    if (total != null) {
      state = state.copyWith(
        transfer: TogetherTransfer(
          transferId: transferId,
          song: song,
          sending: true,
          totalBytes: total,
        ),
      );
    }
    link.send(
      RoomProtocol.transferBegin(
        transferId: transferId,
        song: song,
        totalBytes: total,
      ),
    );
    // 攒成 256KB 的大帧再发：WebSocket 帧数少一个数量级，写盘更连续。
    const chunkTarget = 256 * 1024;
    final buffer = BytesBuilder(copy: false);
    var lastProgressAtMs = 0;

    void flushBuffer() {
      if (buffer.isEmpty) return;
      link.sendBinary(buffer.takeBytes());
    }

    _outgoingSub = source.bytes.listen(
      (chunk) {
        if (_outgoingTransferId != transferId) return;
        if (chunk.isEmpty) return;
        buffer.add(chunk);
        if (buffer.length >= chunkTarget) flushBuffer();
        _outgoingSent += chunk.length;
        final nowMs = _nowMs();
        if (nowMs - lastProgressAtMs < 100) return;
        lastProgressAtMs = nowMs;
        if (mounted && state.transfer?.transferId == transferId) {
          state = state.copyWith(
            transfer: state.transfer!.copyWith(transferredBytes: _outgoingSent),
          );
        }
      },
      onDone: () {
        if (_outgoingTransferId != transferId) return;
        flushBuffer();
        link.send(
          RoomProtocol.transferEnd(
            transferId: transferId,
            totalBytes: _outgoingSent,
          ),
        );
        _outgoingTransferId = null;
        _outgoingSong = null;
        _outgoingLink = null;
        _outgoingSub = null;
        if (mounted && state.transfer?.transferId == transferId) {
          state = state.copyWith(transfer: null, clearTransfer: true);
        }
      },
      onError: (_) {
        if (_outgoingTransferId != transferId) return;
        link.send(RoomProtocol.transferAbort(transferId: transferId));
        _outgoingTransferId = null;
        _outgoingSong = null;
        _outgoingLink = null;
        _outgoingSub = null;
        if (mounted && state.transfer?.transferId == transferId) {
          state = state.copyWith(transfer: null, clearTransfer: true);
        }
      },
      cancelOnError: true,
    );
  }

  Future<void> _abortOutgoing({required bool sendAbort}) async {
    final id = _outgoingTransferId;
    final link = _outgoingLink;
    final sub = _outgoingSub;
    _outgoingTransferId = null;
    _outgoingSong = null;
    _outgoingLink = null;
    _outgoingSub = null;
    _outgoingSent = 0;
    if (sub != null) {
      try {
        await sub.cancel();
      } catch (_) {
        // 已取消忽略。
      }
    }
    if (sendAbort && id != null && link != null) {
      link.send(RoomProtocol.transferAbort(transferId: id));
    }
    if (mounted && id != null && state.transfer?.transferId == id) {
      state = state.copyWith(transfer: null, clearTransfer: true);
    }
  }

  void _handleIncomingBinary(List<int> chunk, {RoomLink? from}) {
    if (chunk.isEmpty) return;
    if (from != null && _incomingLink != null && from != _incomingLink) return;
    final sink = _incomingSink;
    if (sink == null) {
      // begin 帧之后、文件尚未打开完成的短暂窗口内先缓存分片，
      // 避免 WebSocket 顺序到达的音频帧被丢弃。
      if (_incomingTransferId != null) {
        _pendingBinaryChunks.add(List<int>.from(chunk));
      }
      return;
    }
    _writeIncomingChunk(sink, chunk);
  }

  void _writeIncomingChunk(IOSink sink, List<int> chunk) {
    try {
      sink.add(chunk);
      _incomingReceived += chunk.length;
      final nowMs = _nowMs();
      if (nowMs - _lastIncomingProgressAtMs < 100) return;
      _lastIncomingProgressAtMs = nowMs;
      final current = state.transfer;
      if (mounted &&
          current != null &&
          current.transferId == _incomingTransferId) {
        state = state.copyWith(
          transfer: current.copyWith(transferredBytes: _incomingReceived),
        );
      }
    } catch (_) {
      // 写入失败时由 transfer_end 的完整性校验或 abort 清理。
    }
  }

  Future<void> _handleTransferBegin(
    RoomLink link,
    Map<String, dynamic> message,
  ) async {
    final transferId = message['transferId']?.toString() ?? '';
    final song = SongRef.fromJson(message['song']);
    if (transferId.isEmpty || song == null) return;
    if (_pendingRequestId != null && transferId != _pendingRequestId) return;
    final prefetch = _pendingRequestPrefetch && transferId == _pendingRequestId;
    final currentSong = state.playback.song;
    final isCurrent = currentSong != null && currentSong.sameTrack(song);
    final isNext = prefetch && state.playback.nextSong?.sameTrack(song) == true;
    if (!isCurrent && !isNext) {
      link.send(
        RoomProtocol.transferAbort(transferId: transferId, reason: 'stale'),
      );
      return;
    }
    _incomingIsPrefetch = prefetch;

    // 旧传输先摘下来异步清理，新传输的身份在任何 await 之前同步登记，
    // 这样紧随 begin 之后到达的二进制分片一定会落入本次传输的缓存/文件。
    final oldSink = _incomingSink;
    final oldFile = _incomingFile;
    final oldPrepare = _incomingPrepare;
    _incomingSink = null;
    _incomingFile = null;
    _incomingPrepare = null;
    if (oldSink != null || oldFile != null || oldPrepare != null) {
      unawaited(
        _disposeIncoming(oldSink, oldFile, oldPrepare, deleteFile: true),
      );
    }

    _incomingTransferId = transferId;
    _incomingTransferSong = song;
    _incomingLink = link;
    _incomingReceived = 0;
    _pendingBinaryChunks.clear();
    final totalRaw = message['totalBytes'];
    _incomingExpectedBytes = totalRaw is num ? totalRaw.toInt() : null;
    _pendingRequestId = null;
    _pendingRequestSong = null;
    final prepare = _prepareIncomingFile(transferId, song, link);
    _incomingPrepare = prepare;
    await prepare;
  }

  Future<void> _disposeIncoming(
    IOSink? sink,
    File? file,
    Future<void>? prepare, {
    required bool deleteFile,
  }) async {
    if (prepare != null) {
      try {
        await prepare;
      } catch (_) {
        // 忽略旧传输准备失败。
      }
    }
    if (sink != null) {
      try {
        await sink.close();
      } catch (_) {
        // 忽略关闭失败。
      }
    }
    if (deleteFile && file != null) {
      try {
        if (file.existsSync()) file.deleteSync();
      } catch (_) {
        // 忽略删除失败。
      }
    }
  }

  Future<void> _prepareIncomingFile(
    String transferId,
    SongRef song,
    RoomLink link,
  ) async {
    try {
      final base = await _relayTempDir();
      final dir = Directory('$base${Platform.pathSeparator}together_relay');
      if (!dir.existsSync()) dir.createSync(recursive: true);
      final safe = _safeFileName(song.id);
      final file = File(
        '${dir.path}${Platform.pathSeparator}${song.platform}_$safe.audio',
      );
      final sink = file.openWrite();
      if (!mounted || _incomingTransferId != transferId) {
        try {
          await sink.close();
        } catch (_) {}
        return;
      }
      _incomingSink = sink;
      _incomingFile = file;
      for (final chunk in _pendingBinaryChunks) {
        _writeIncomingChunk(sink, chunk);
      }
      _pendingBinaryChunks.clear();
      state = state.copyWith(
        transfer: TogetherTransfer(
          transferId: transferId,
          song: song,
          sending: false,
          totalBytes: _incomingExpectedBytes,
        ),
      );
    } catch (_) {
      link.send(
        RoomProtocol.transferAbort(transferId: transferId, reason: 'io'),
      );
      if (_incomingTransferId == transferId) {
        _incomingTransferId = null;
        _incomingTransferSong = null;
        _incomingLink = null;
        _incomingExpectedBytes = null;
        _pendingBinaryChunks.clear();
      }
      if (mounted) {
        state = state.copyWith(transfer: null, clearTransfer: true);
      }
    }
  }

  Future<void> _handleTransferEnd(
    RoomLink link,
    Map<String, dynamic> message,
  ) async {
    final transferId = message['transferId']?.toString() ?? '';
    if (_incomingTransferId == null || transferId != _incomingTransferId) {
      return;
    }
    final prepare = _incomingPrepare;
    if (prepare != null) {
      try {
        await prepare;
      } catch (_) {
        // 准备阶段失败时按下面的完整性校验处理。
      }
    }
    if (_incomingTransferId != transferId) return;
    final song = _incomingTransferSong;
    final sink = _incomingSink;
    final file = _incomingFile;
    final received = _incomingReceived;
    final expected = _incomingExpectedBytes;
    final declared = message['totalBytes'];
    _incomingTransferId = null;
    _incomingTransferSong = null;
    _incomingPrepare = null;
    _incomingSink = null;
    _incomingFile = null;
    _incomingLink = null;
    _incomingExpectedBytes = null;
    _incomingReceived = 0;
    _pendingBinaryChunks.clear();

    var ok = song != null && file != null && received > 0;
    if (declared is num && declared.toInt() != received) ok = false;
    if (expected != null && expected != received) ok = false;
    try {
      if (sink != null) {
        await sink.flush();
        await sink.close();
      }
    } catch (_) {
      ok = false;
    }
    if (!ok || song == null || file == null) {
      if (file != null) {
        try {
          if (file.existsSync()) file.deleteSync();
        } catch (_) {
          // 忽略清理失败。
        }
      }
      if (mounted) {
        state = state.copyWith(transfer: null, clearTransfer: true);
      }
      _appendLocalSystem(Tk.togetherTransferFailed);
      return;
    }
    sharedFiles.register(platform: song.platform, id: song.id, path: file.path);
    _prefetchedKeys.add('${song.platform}:${song.id}');
    final wasPrefetch = _incomingIsPrefetch;
    _incomingIsPrefetch = false;
    if (!mounted) return;
    state = state.copyWith(transfer: null, clearTransfer: true);
    final playback = state.playback;
    if (playback.song != null && playback.song!.sameTrack(song)) {
      _appendLocalSystem(Tk.togetherSystemTransferDone(song.name));
      unawaited(_replayWithLocalCopy(playback));
    } else if (!wasPrefetch) {
      _appendLocalSystem(Tk.togetherSystemTransferDone(song.name));
    }
  }

  Future<void> _replayWithLocalCopy(RoomPlaybackState playback) async {
    if (_role == TogetherRole.host) {
      await _bridge.applyRemote(playback, clockOffsetMs: 0, forceReload: true);
      if (!mounted) return;
      final playerState = await _actions.readState();
      _bridge.resetBaseline(playerState);
      if (!mounted) return;
      final updated = _playbackFromState(
        playerState,
        version: state.playback.version + 1,
        actor: _selfNickname,
      );
      state = state.copyWith(playback: updated);
      _broadcastState();
    } else {
      await _bridge.applyRemote(
        playback,
        clockOffsetMs: state.clockOffsetMs,
        forceReload: true,
      );
    }
  }

  Future<void> _handleTransferAbort(
    RoomLink link,
    Map<String, dynamic> message,
  ) async {
    final transferId = message['transferId']?.toString() ?? '';
    if (transferId == _incomingTransferId) {
      await _cleanupIncoming(deleteFile: true);
      if (mounted) {
        state = state.copyWith(transfer: null, clearTransfer: true);
      }
      _appendLocalSystem(Tk.togetherTransferFailed);
    } else if (transferId == _outgoingTransferId) {
      await _abortOutgoing(sendAbort: false);
    }
  }

  void _handleTransferUnavailable(RoomLink link, Map<String, dynamic> message) {
    final transferId = message['transferId']?.toString() ?? '';
    if (_pendingRequestId != transferId) return;
    final song = SongRef.fromJson(message['song']) ?? _pendingRequestSong;
    _pendingRequestId = null;
    _pendingRequestSong = null;
    _pendingRequestPrefetch = false;
    if (mounted) {
      state = state.copyWith(transfer: null, clearTransfer: true);
    }
    _appendLocalSystem(Tk.togetherTransferUnavailable(song?.name ?? ''));
  }

  Future<void> _cleanupIncoming({required bool deleteFile}) async {
    final prepare = _incomingPrepare;
    final sink = _incomingSink;
    final file = _incomingFile;
    _incomingPrepare = null;
    _incomingSink = null;
    _incomingFile = null;
    _incomingTransferId = null;
    _incomingTransferSong = null;
    _incomingLink = null;
    _incomingReceived = 0;
    _incomingExpectedBytes = null;
    _incomingIsPrefetch = false;
    _pendingBinaryChunks.clear();
    await _disposeIncoming(sink, file, prepare, deleteFile: deleteFile);
  }

  void _onRoomSongChanged(SongRef? newSong) {
    if (_requestedTransferKey != null) {
      final key = newSong == null ? null : '${newSong.platform}:${newSong.id}';
      if (_requestedTransferKey != key) _requestedTransferKey = null;
    }
    final pendingSong = _pendingRequestSong;
    if (pendingSong != null &&
        (newSong == null || !pendingSong.sameTrack(newSong))) {
      _pendingRequestId = null;
      _pendingRequestSong = null;
      if (mounted && state.transfer?.waiting == true) {
        state = state.copyWith(transfer: null, clearTransfer: true);
      }
    }
    final incomingSong = _incomingTransferSong;
    if (incomingSong != null &&
        (newSong == null || !incomingSong.sameTrack(newSong))) {
      final id = _incomingTransferId;
      final link = _incomingLink ?? _peerLink;
      unawaited(_cleanupIncoming(deleteFile: true));
      if (id != null && link != null) {
        link.send(
          RoomProtocol.transferAbort(transferId: id, reason: 'song_changed'),
        );
      }
      if (mounted &&
          state.transfer != null &&
          state.transfer!.transferId == id) {
        state = state.copyWith(transfer: null, clearTransfer: true);
      }
    }
    final outgoingSong = _outgoingSong;
    if (outgoingSong != null &&
        (newSong == null || !outgoingSong.sameTrack(newSong))) {
      unawaited(_abortOutgoing(sendAbort: true));
    }
  }

  void _resetTransferState() {
    _requestedTransferKey = null;
    _pendingRequestId = null;
    _pendingRequestSong = null;
    _pendingRequestPrefetch = false;
    _incomingIsPrefetch = false;
  }

  Future<void> _clearRelayFiles() async {
    sharedFiles.clear();
    await _cacheStore.clear();
  }

  void _appendLocalSystem(String text) {
    if (!mounted) return;
    final nowMs = _nowMs();
    _appendMessage(
      RoomChatMessage(
        id: 'local_sys_${nowMs}_${_counter++}',
        fromId: 'system',
        nickname: '',
        text: text,
        sentAtMs: nowMs,
        isSystem: true,
      ),
    );
  }

  static String _safeFileName(String id) {
    final safe = id.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final suffix = id.hashCode.abs().toRadixString(16);
    if (safe.length > 48) {
      return '${safe.substring(0, 48)}_$suffix';
    }
    return '${safe}_$suffix';
  }

  // ---------------------------------------------------------------------------
  // 清理
  // ---------------------------------------------------------------------------

  Future<void> _cleanupGuest() async {
    _pingTimer?.cancel();
    _pingTimer = null;
    _pendingPingT0 = null;
    _livenessTimer?.cancel();
    _livenessTimer = null;
    _preloadTimer?.cancel();
    _preloadTimer = null;
    _reconnecting = false;
    _prefetchedKeys.clear();
    _pendingRequestPrefetch = false;
    _incomingIsPrefetch = false;
    await _guestSub?.cancel();
    _guestSub = null;
    await _guestBinarySub?.cancel();
    _guestBinarySub = null;
    final link = _guestLink;
    _guestLink = null;
    if (link != null) {
      try {
        await link.close();
      } catch (_) {
        // 已关闭忽略。
      }
    }
    _joinCompleter = null;
  }

  Future<void> _cleanupHost() async {
    await _serverConnectionSub?.cancel();
    _serverConnectionSub = null;
    final peers = _hostPeers.values.toList();
    _hostPeers.clear();
    for (final peer in peers) {
      await peer.subscription?.cancel();
      await peer.binarySubscription?.cancel();
      try {
        await peer.link.close();
      } catch (_) {
        // 已关闭忽略。
      }
    }
    final server = _server;
    _server = null;
    if (server != null) {
      try {
        await server.stop();
      } catch (_) {
        // 已关闭忽略。
      }
    }
  }

  @override
  void dispose() {
    _pingTimer?.cancel();
    _livenessTimer?.cancel();
    _preloadTimer?.cancel();
    final server = _server;
    if (server != null) {
      unawaited(server.stop());
    }
    final guest = _guestLink;
    if (guest != null) {
      unawaited(guest.close());
    }
    for (final peer in _hostPeers.values) {
      unawaited(peer.link.close());
    }
    _hostPeers.clear();
    super.dispose();
  }
}

class _HostPeer {
  _HostPeer(this.link);

  final RoomLink link;
  StreamSubscription<Map<String, dynamic>>? subscription;
  StreamSubscription<List<int>>? binarySubscription;
  bool identified = false;
  String clientId = '';
  String nickname = '';
}

/// 生产环境把播放器操作适配为 [PlaybackActions]。
class PlayerNotifierPlaybackActions implements PlaybackActions {
  PlayerNotifierPlaybackActions(this._ref);

  final Ref _ref;

  PlayerNotifier get _notifier => _ref.read(playerProvider.notifier);

  @override
  Future<PlayerState> readState() async => _ref.read(playerProvider);

  @override
  Future<void> playSong(Song song) => _notifier.playSong(song);

  @override
  Future<void> seek(Duration position) => _notifier.seek(position);

  @override
  Future<void> play() async {
    if (!_ref.read(playerProvider).isPlaying) {
      await _notifier.togglePlay();
    }
  }

  @override
  Future<void> pause() => _notifier.pause();

  @override
  Future<void> skipToNext() => _notifier.skipToNext();

  @override
  Future<void> skipToPrevious() => _notifier.skipToPrevious();

  @override
  Future<void> setRoomPlaybackMode(bool enabled) async {
    _notifier.setRoomPlaybackMode(enabled);
  }
}

final togetherControllerProvider =
    StateNotifierProvider<TogetherController, TogetherState>((ref) {
      final controller = TogetherController(
        actions: PlayerNotifierPlaybackActions(ref),
        sessionStore: HiveTogetherSessionStore(),
        identityStore: HiveTogetherIdentityStore(),
        sharedFiles: ref.read(sharedPlaybackFileStoreProvider),
      );
      ref.listen<PlayerState>(
        playerProvider,
        (previous, next) => controller.onPlayerState(next),
      );
      return controller;
    });
