import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/router/player_route.dart';
import '../../core/utils/snackbar_helper.dart';
import '../../features/listen_together/application/room_controller.dart';
import '../../features/listen_together/application/together_state.dart';
import '../../features/listen_together/data/room_discovery.dart';
import '../../features/listen_together/domain/room_models.dart';
import '../glass/tingke_glass.dart';
import '../l10n/tingke_strings.dart';

/// 底部「一起听」页：创建/加入房间、房间内成员与同步状态、聊天、历史记录。
///
/// 同一 Wi-Fi 或热点下，房主创建房间生成 4 位房间码，对方输入房间码后通过
/// 局域网 UDP 广播发现并直连，不依赖任何服务器。
class TingkeTogetherPage extends ConsumerStatefulWidget {
  const TingkeTogetherPage({super.key});

  @override
  ConsumerState<TingkeTogetherPage> createState() => _TingkeTogetherPageState();
}

class _TingkeTogetherPageState extends ConsumerState<TingkeTogetherPage> {
  final TextEditingController _nicknameController = TextEditingController();
  final TextEditingController _codeController = TextEditingController();
  final TextEditingController _manualController = TextEditingController();
  final TextEditingController _chatController = TextEditingController();
  final ScrollController _chatScrollController = ScrollController();
  bool _showManual = false;

  // 附近的房间（同一 Wi-Fi 下的房主每秒广播 presence，这里收下来列表展示）
  NearbyRoomScanner? _nearbyScanner;
  StreamSubscription<List<DiscoveredRoom>>? _nearbySub;
  List<DiscoveredRoom> _nearbyRooms = const <DiscoveredRoom>[];
  bool _nearbyScanning = false;

  @override
  void initState() {
    super.initState();
    ref.listenManual<TogetherState>(togetherControllerProvider, (
      previous,
      next,
    ) {
      if (next.messages.length != (previous?.messages.length ?? 0)) {
        _scrollChatToBottom();
      }
      if (next.phase == TogetherPhase.idle && (previous?.inRoom ?? false)) {
        _codeController.clear();
        _manualController.clear();
        _chatController.clear();
        unawaited(
          ref.read(togetherControllerProvider.notifier).refreshTogetherCache(),
        );
      }
      if (next.nickname.isNotEmpty && _nicknameController.text.trim().isEmpty) {
        _nicknameController.text = next.nickname;
      }
      // 进房前必须先停掉扫描：房主的 UDP 应答器要绑同一个端口。
      if (next.inRoom || next.busy) {
        unawaited(_stopNearbyScan());
      } else if (previous != null && (previous.inRoom || previous.busy)) {
        unawaited(_startNearbyScan());
      }
    });
    unawaited(_startNearbyScan());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final nickname = ref.read(togetherControllerProvider).nickname;
      if (nickname.isNotEmpty && _nicknameController.text.isEmpty) {
        _nicknameController.text = nickname;
      }
      unawaited(
        ref.read(togetherControllerProvider.notifier).refreshTogetherCache(),
      );
    });
  }

  @override
  void dispose() {
    unawaited(_stopNearbyScan());
    _nicknameController.dispose();
    _codeController.dispose();
    _manualController.dispose();
    _chatController.dispose();
    _chatScrollController.dispose();
    super.dispose();
  }

  void _scrollChatToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_chatScrollController.hasClients) return;
      _chatScrollController.animateTo(
        _chatScrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _startNearbyScan() async {
    if (_nearbyScanning) return;
    final current = ref.read(togetherControllerProvider);
    if (current.inRoom || current.busy) return;
    final controller = ref.read(togetherControllerProvider.notifier);
    final scanner = NearbyRoomScanner(discoveryPort: controller.discoveryPort);
    _nearbyScanner = scanner;
    _nearbyScanning = true;
    _nearbySub = scanner.rooms.listen((rooms) {
      if (!mounted) return;
      setState(() => _nearbyRooms = rooms);
    });
    await scanner.start();
  }

  Future<void> _stopNearbyScan() async {
    if (!_nearbyScanning && _nearbyScanner == null) return;
    _nearbyScanning = false;
    await _nearbySub?.cancel();
    _nearbySub = null;
    final scanner = _nearbyScanner;
    _nearbyScanner = null;
    if (scanner != null) {
      await scanner.stop();
      scanner.dispose();
    }
    if (mounted && _nearbyRooms.isNotEmpty) {
      setState(() => _nearbyRooms = const <DiscoveredRoom>[]);
    }
  }

  Future<void> _createRoom() async {
    await _stopNearbyScan();
    final controller = ref.read(togetherControllerProvider.notifier);
    await controller.hostRoom(_nicknameController.text);
    if (!mounted) return;
    final state = ref.read(togetherControllerProvider);
    if (!state.inRoom && !state.busy) unawaited(_startNearbyScan());
  }

  Future<void> _joinNearby(DiscoveredRoom room) async {
    await _stopNearbyScan();
    final controller = ref.read(togetherControllerProvider.notifier);
    await controller.joinRoom(
      code: room.code,
      nickname: _nicknameController.text,
      manualHost: room.host,
      manualPort: room.port,
    );
    if (!mounted) return;
    final state = ref.read(togetherControllerProvider);
    if (!state.inRoom && !state.busy) unawaited(_startNearbyScan());
  }

  Future<void> _joinRoom() async {
    final code = _codeController.text.trim();
    String? host;
    int? port;
    if (_showManual && _manualController.text.trim().isNotEmpty) {
      final raw = _manualController.text.trim();
      final separator = raw.lastIndexOf(':');
      if (separator <= 0 || separator == raw.length - 1) {
        showErrorSnackBar(context, Tk.togetherManualInvalid);
        return;
      }
      final parsedPort = int.tryParse(raw.substring(separator + 1));
      if (parsedPort == null || parsedPort <= 0 || parsedPort > 65535) {
        showErrorSnackBar(context, Tk.togetherManualInvalid);
        return;
      }
      host = raw.substring(0, separator);
      port = parsedPort;
    }
    await _stopNearbyScan();
    final controller = ref.read(togetherControllerProvider.notifier);
    await controller.joinRoom(
      code: code,
      nickname: _nicknameController.text,
      manualHost: host,
      manualPort: port,
    );
    if (!mounted) return;
    final state = ref.read(togetherControllerProvider);
    if (!state.inRoom && !state.busy) unawaited(_startNearbyScan());
  }

  void _sendChat() {
    final text = _chatController.text.trim();
    if (text.isEmpty) return;
    ref.read(togetherControllerProvider.notifier).sendChat(text);
    _chatController.clear();
  }

  Future<void> _confirmLeave() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text(Tk.togetherLeaveConfirmTitle),
        content: const Text(Tk.togetherLeaveConfirmBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text(Tk.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text(Tk.togetherLeave),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await ref.read(togetherControllerProvider.notifier).leaveRoom();
    }
  }

  Future<void> _confirmClearCache() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text(Tk.togetherClearCacheConfirmTitle),
        content: const Text(Tk.togetherClearCacheConfirmBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text(Tk.cancel),
          ),
          FilledButton(
            key: const Key('together-clear-cache-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text(Tk.togetherClearCache),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await ref.read(togetherControllerProvider.notifier).clearTogetherCache();
    if (!mounted) return;
    showSuccessSnackBar(context, Tk.togetherClearCacheDone);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(togetherControllerProvider);
    return ListView(
      key: const Key('together-page'),
      // 32 是原有留白；MediaQuery.padding.bottom 里带着悬浮 chrome 的高度
      // （Scaffold extendBody），否则页面底部会被玻璃导航挡住。
      padding: EdgeInsets.fromLTRB(
        16,
        16,
        16,
        32 + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        Text(
          Tk.togetherTitle,
          style: Theme.of(context).textTheme.headlineSmall
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
        if (state.error != null) ...[
          const SizedBox(height: 12),
          _ErrorBanner(message: state.error!),
        ],
        const SizedBox(height: 14),
        if (state.busy)
          _BusyCard(isStarting: state.phase == TogetherPhase.starting)
        else if (state.inRoom)
          _RoomView(
            state: state,
            chatController: _chatController,
            chatScrollController: _chatScrollController,
            onSendChat: _sendChat,
            onLeave: _confirmLeave,
          )
        else ...[
          _LobbyView(
            state: state,
            nicknameController: _nicknameController,
            codeController: _codeController,
            manualController: _manualController,
            showManual: _showManual,
            nearbyRooms: _nearbyRooms,
            onToggleManual: () => setState(() => _showManual = !_showManual),
            onCreate: _createRoom,
            onJoin: _joinRoom,
            onJoinNearby: _joinNearby,
          ),
          const SizedBox(height: 14),
          _CacheCard(
            bytes: state.togetherCacheBytes,
            onClear: _confirmClearCache,
          ),
          const SizedBox(height: 18),
          _HistorySection(history: state.history),
        ],
      ],
    );
  }
}

class _BusyCard extends StatelessWidget {
  const _BusyCard({required this.isStarting});

  final bool isStarting;

  @override
  Widget build(BuildContext context) {
    return TingkeGlassPanel(
      padding: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Row(
          children: [
            const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2.4),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                isStarting ? Tk.togetherCreateRoom : Tk.togetherJoin,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: cs.errorContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline, size: 18, color: cs.onErrorContainer),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(color: cs.onErrorContainer, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}

class _LobbyView extends StatelessWidget {
  const _LobbyView({
    required this.state,
    required this.nicknameController,
    required this.codeController,
    required this.manualController,
    required this.showManual,
    required this.nearbyRooms,
    required this.onToggleManual,
    required this.onCreate,
    required this.onJoin,
    required this.onJoinNearby,
  });

  final TogetherState state;
  final TextEditingController nicknameController;
  final TextEditingController codeController;
  final TextEditingController manualController;
  final bool showManual;
  final List<DiscoveredRoom> nearbyRooms;
  final VoidCallback onToggleManual;
  final VoidCallback onCreate;
  final VoidCallback onJoin;
  final ValueChanged<DiscoveredRoom> onJoinNearby;

  @override
  Widget build(BuildContext context) {
    final busy = state.busy;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const Key('together-nickname'),
          controller: nicknameController,
          maxLength: 20,
          decoration: const InputDecoration(
            labelText: Tk.togetherNickname,
            hintText: Tk.togetherNicknameHint,
            border: OutlineInputBorder(),
            counterText: '',
          ),
        ),
        const SizedBox(height: 12),
        TingkeGlassPanel(
          padding: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton.icon(
                  key: const Key('together-create'),
                  onPressed: busy ? null : onCreate,
                  icon: const Icon(Icons.add_rounded),
                  label: const Text(Tk.togetherCreateRoom),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        TingkeGlassPanel(
          padding: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  Tk.togetherJoinTitle,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const Key('together-code'),
                  controller: codeController,
                  keyboardType: TextInputType.number,
                  maxLength: 4,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: Tk.togetherCodeLabel,
                    hintText: Tk.togetherCodeHint,
                    border: OutlineInputBorder(),
                    counterText: '',
                  ),
                ),
                if (showManual) ...[
                  const SizedBox(height: 10),
                  TextField(
                    key: const Key('together-manual'),
                    controller: manualController,
                    decoration: const InputDecoration(
                      labelText: Tk.togetherManualLabel,
                      hintText: Tk.togetherManualHint,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    key: const Key('together-manual-toggle'),
                    onPressed: onToggleManual,
                    child: Text(Tk.togetherManualToggle),
                  ),
                ),
                const SizedBox(height: 4),
                FilledButton.tonalIcon(
                  key: const Key('together-join'),
                  onPressed: busy ? null : onJoin,
                  icon: const Icon(Icons.login_rounded),
                  label: const Text(Tk.togetherJoin),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        _NearbyRoomsCard(rooms: nearbyRooms, onJoin: onJoinNearby),
      ],
    );
  }
}

/// 同一 Wi-Fi 下的「附近的房间」：房主每秒广播 presence，点一下直接加入。
class _NearbyRoomsCard extends StatelessWidget {
  const _NearbyRoomsCard({required this.rooms, required this.onJoin});

  final List<DiscoveredRoom> rooms;
  final ValueChanged<DiscoveredRoom> onJoin;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return TingkeGlassPanel(
      padding: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.wifi_tethering_rounded, size: 18, color: cs.primary),
                const SizedBox(width: 8),
                Text(Tk.togetherNearbyTitle, style: textTheme.titleSmall),
              ],
            ),
            const SizedBox(height: 8),
            if (rooms.isEmpty)
              Text(
                Tk.togetherNearbySearching,
                key: const Key('together-nearby-empty'),
                style: textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              )
            else
              for (final room in rooms)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: OutlinedButton(
                    key: ValueKey('together-nearby-${room.code}'),
                    onPressed: () => onJoin(room),
                    child: Row(
                      children: [
                        Icon(
                          Icons.headphones_rounded,
                          size: 18,
                          color: cs.primary,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            room.nickname.isEmpty
                                ? Tk.togetherNearbyUnnamed
                                : room.nickname,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Text(
                          room.code,
                          style: textTheme.labelLarge?.copyWith(
                            color: cs.primary,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.2,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          Icons.chevron_right_rounded,
                          size: 18,
                          color: cs.onSurfaceVariant,
                        ),
                      ],
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

class _RoomView extends StatelessWidget {
  const _RoomView({
    required this.state,
    required this.chatController,
    required this.chatScrollController,
    required this.onSendChat,
    required this.onLeave,
  });

  final TogetherState state;
  final TextEditingController chatController;
  final ScrollController chatScrollController;
  final VoidCallback onSendChat;
  final VoidCallback onLeave;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _RoomHeaderCard(state: state),
        if (state.transfer != null) ...[
          const SizedBox(height: 12),
          _TransferCard(transfer: state.transfer!),
        ],
        const SizedBox(height: 12),
        _NowPlayingCard(state: state),
        const SizedBox(height: 12),
        _ChatCard(
          state: state,
          chatController: chatController,
          chatScrollController: chatScrollController,
          onSendChat: onSendChat,
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          key: const Key('together-leave'),
          onPressed: onLeave,
          icon: const Icon(Icons.logout_rounded),
          label: const Text(Tk.togetherLeave),
        ),
      ],
    );
  }
}

class _RoomHeaderCard extends StatelessWidget {
  const _RoomHeaderCard({required this.state});

  final TogetherState state;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final peer = state.peer;
    final status = state.isHost
        ? (state.hasPeer ? Tk.togetherPeerJoined : Tk.togetherWaitingPeer)
        : Tk.togetherPeerJoined;
    return TingkeGlassPanel(
      padding: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        Tk.togetherRoomCode,
                        style: TextStyle(
                          fontSize: 12,
                          color: cs.onSurface.withValues(alpha: 0.75),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        state.roomCode,
                        key: const Key('together-room-code'),
                        style: TextStyle(
                          fontSize: 34,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 6,
                          color: cs.onSurface,
                        ),
                      ),
                    ],
                  ),
                ),
                Chip(
                  label: Text(
                    state.isHost ? Tk.togetherRoleHost : Tk.togetherRoleGuest,
                    style: const TextStyle(fontSize: 12),
                  ),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              status,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: cs.onSurface,
              ),
            ),
            if (state.isHost && state.manualAddress != null) ...[
              const SizedBox(height: 6),
              Text(
                '${Tk.togetherManualAddress}: ${state.manualAddress}',
                key: const Key('together-manual-address'),
                style: TextStyle(
                  fontSize: 12,
                  color: cs.onSurface.withValues(alpha: 0.85),
                ),
              ),
            ],
            if (peer != null || state.members.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final member in state.members)
                    Chip(
                      avatar: Icon(
                        member.isHost
                            ? Icons.star_rounded
                            : Icons.person_rounded,
                        size: 16,
                      ),
                      label: Text(
                        member.clientId == state.selfId
                            ? '${member.nickname}（${member.isHost ? Tk.togetherHostBadge : Tk.togetherGuestBadge}）'
                            : member.nickname,
                        style: const TextStyle(fontSize: 12),
                      ),
                      visualDensity: VisualDensity.compact,
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _TransferCard extends StatelessWidget {
  const _TransferCard({required this.transfer});

  final TogetherTransfer transfer;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final waiting = transfer.waiting;
    final label = waiting
        ? Tk.togetherTransferWaiting
        : (transfer.sending
              ? Tk.togetherTransferSending
              : Tk.togetherTransferReceiving);
    final progress = transfer.progress;
    return TingkeGlassPanel(
      key: const Key('together-transfer-card'),
      padding: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  transfer.sending
                      ? Icons.upload_rounded
                      : Icons.download_rounded,
                  size: 18,
                  color: cs.onSurface,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '$label 《${transfer.song.name}》',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: cs.onSurface,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (waiting)
              LinearProgressIndicator(color: cs.onSurface)
            else if (progress != null)
              LinearProgressIndicator(value: progress, color: cs.onSurface)
            else
              LinearProgressIndicator(color: cs.onSurface),
            if (!waiting && transfer.totalBytes != null) ...[
              const SizedBox(height: 4),
              Text(
                '${_formatBytes(transfer.transferredBytes)} / ${_formatBytes(transfer.totalBytes!)}',
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 11,
                  color: cs.onSurface.withValues(alpha: 0.8),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

String _formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  final kb = bytes / 1024;
  if (kb < 1024) return '${kb.toStringAsFixed(0)} KB';
  final mb = kb / 1024;
  return '${mb.toStringAsFixed(1)} MB';
}

class _NowPlayingCard extends StatelessWidget {
  const _NowPlayingCard({required this.state});

  final TogetherState state;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final playback = state.playback;
    final song = playback.song;
    final positionMs = playback.expectedPositionMs(
      localNowMs: DateTime.now().millisecondsSinceEpoch,
      clockOffsetMs: state.clockOffsetMs,
    );
    return TingkeGlassPanel(
      padding: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.music_note_rounded, size: 18, color: cs.primary),
                const SizedBox(width: 6),
                Text(
                  Tk.togetherNowPlaying,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const Spacer(),
                if (song != null)
                  Text(
                    '${_formatDuration(positionMs)} / ${_formatDuration(song.durationMs)}',
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: cs.onSurfaceVariant),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            if (song == null)
              Text(
                Tk.togetherNothingPlaying,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: cs.onSurfaceVariant),
              )
            else ...[
              Text(
                song.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w600),
              ),
              if (song.artist.isNotEmpty)
                Text(
                  song.artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: cs.onSurfaceVariant),
                ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Icon(
                    playback.playing
                        ? Icons.play_arrow_rounded
                        : Icons.pause_rounded,
                    size: 16,
                    color: cs.primary,
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      playback.actor ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: cs.onSurfaceVariant),
                    ),
                  ),
                  TextButton(
                    onPressed: () => pushPlayerOnce(context),
                    child: const Text(Tk.togetherNowPlaying),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ChatCard extends StatelessWidget {
  const _ChatCard({
    required this.state,
    required this.chatController,
    required this.chatScrollController,
    required this.onSendChat,
  });

  final TogetherState state;
  final TextEditingController chatController;
  final ScrollController chatScrollController;
  final VoidCallback onSendChat;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final messages = state.messages;
    return TingkeGlassPanel(
      padding: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              Tk.togetherChatTitle,
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 220,
              child: messages.isEmpty
                  ? Center(
                      child: Text(
                        Tk.togetherChatEmpty,
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: cs.onSurfaceVariant),
                      ),
                    )
                  : ListView.builder(
                      key: const Key('together-chat-list'),
                      controller: chatScrollController,
                      itemCount: messages.length,
                      itemBuilder: (context, index) => _ChatBubble(
                        message: messages[index],
                        isSelf:
                            !messages[index].isSystem &&
                            messages[index].fromId == state.selfId,
                      ),
                    ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('together-chat-input'),
                    controller: chatController,
                    maxLength: 500,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => onSendChat(),
                    decoration: const InputDecoration(
                      hintText: Tk.togetherChatHint,
                      border: OutlineInputBorder(),
                      isDense: true,
                      counterText: '',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  key: const Key('together-chat-send'),
                  onPressed: onSendChat,
                  child: const Text(Tk.togetherSend),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ChatBubble extends StatelessWidget {
  const _ChatBubble({required this.message, required this.isSelf});

  final RoomChatMessage message;
  final bool isSelf;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    if (message.isSystem) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Center(
          child: Text(
            message.text,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: cs.onSurfaceVariant),
          ),
        ),
      );
    }
    return Align(
      alignment: isSelf ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        constraints: const BoxConstraints(maxWidth: 260),
        decoration: BoxDecoration(
          color: isSelf ? cs.primaryContainer : cs.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!isSelf && message.nickname.isNotEmpty)
              Text(
                message.nickname,
                style: Theme.of(context).textTheme.labelSmall
                    ?.copyWith(color: cs.onSurfaceVariant),
              ),
            Text(message.text, style: const TextStyle(fontSize: 14)),
          ],
        ),
      ),
    );
  }
}

class _CacheCard extends StatelessWidget {
  const _CacheCard({required this.bytes, required this.onClear});

  final int bytes;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final hasCache = bytes > 0;
    return TingkeGlassPanel(
      key: const Key('together-cache-card'),
      padding: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  Icons.cleaning_services_outlined,
                  size: 18,
                  color: cs.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    Tk.togetherCacheTitle,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                Text(
                  hasCache ? _formatBytes(bytes) : Tk.togetherCacheEmpty,
                  key: const Key('together-cache-size'),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: hasCache ? cs.primary : cs.onSurfaceVariant,
                    fontWeight: hasCache ? FontWeight.w600 : null,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton.icon(
                key: const Key('together-clear-cache'),
                onPressed: hasCache ? onClear : null,
                icon: const Icon(Icons.delete_outline_rounded, size: 18),
                label: const Text(Tk.togetherClearCache),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HistorySection extends StatelessWidget {
  const _HistorySection({required this.history});

  final List<TogetherSessionRecord> history;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          Tk.togetherHistoryTitle,
          style: Theme.of(context).textTheme.titleMedium
              ?.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        if (history.isEmpty)
          Text(
            Tk.togetherHistoryEmpty,
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: cs.onSurfaceVariant),
          )
        else
          for (final record in history)
            _HistoryTile(
              key: ValueKey('together-history-${record.id}'),
              record: record,
            ),
      ],
    );
  }
}

class _HistoryTile extends StatelessWidget {
  const _HistoryTile({super.key, required this.record});

  final TogetherSessionRecord record;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isHost = record.role == 'host';
    final peer = record.peerNickname.isEmpty
        ? Tk.togetherNoPeer
        : '${Tk.togetherWithPeer} ${record.peerNickname}';
    final duration = _formatSessionDuration(record);
    return TingkeGlassPanel(
      margin: const EdgeInsets.only(bottom: 8),
      padding: EdgeInsets.zero,
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 12),
        childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        title: Text(
          '${_formatDateTime(record.startedAtMs)} · $peer',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          '${isHost ? Tk.togetherRoleHost : Tk.togetherRoleGuest} · '
          '${record.songCount} ${Tk.togetherHistorySongCount} · '
          '${record.chatCount} ${Tk.togetherHistoryChatCount}'
          '${duration.isEmpty ? '' : ' · $duration'}',
          style: const TextStyle(fontSize: 12),
        ),
        children: [
          if (record.events.isEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                Tk.togetherHistoryEmpty,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: cs.onSurfaceVariant),
              ),
            )
          else
            for (final event in record.events)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 44,
                      child: Text(
                        _formatClock(event.atMs),
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: cs.onSurfaceVariant),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        _formatEvent(event),
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}

String _formatEvent(TogetherEventRecord event) {
  final label = switch (event.type) {
    'join' => Tk.togetherEventJoin,
    'leave' => Tk.togetherEventLeave,
    'chat' => Tk.togetherEventChat,
    'playSong' => Tk.togetherEventPlaySong,
    'next' => Tk.togetherEventNext,
    'previous' => Tk.togetherEventPrevious,
    'seek' => Tk.togetherEventSeek,
    'play' => Tk.togetherEventPlay,
    'pause' => Tk.togetherEventPause,
    _ => event.type,
  };
  final actor = event.actor.isEmpty ? '' : '${event.actor} · ';
  if (event.type == 'chat') return '$actor${event.detail}';
  if (event.type == 'seek') {
    return '$actor$label ${_formatDuration(event.positionMs ?? 0)}';
  }
  if (event.detail.isNotEmpty) return '$actor$label《${event.detail}》';
  return '$actor$label';
}

String _formatDuration(int ms) {
  final totalSeconds = ms <= 0 ? 0 : ms ~/ 1000;
  final minutes = totalSeconds ~/ 60;
  final seconds = totalSeconds % 60;
  return '$minutes:${seconds.toString().padLeft(2, '0')}';
}

String _formatClock(int ms) {
  final time = DateTime.fromMillisecondsSinceEpoch(ms);
  final hour = time.hour.toString().padLeft(2, '0');
  final minute = time.minute.toString().padLeft(2, '0');
  return '$hour:$minute';
}

String _formatDateTime(int ms) {
  final time = DateTime.fromMillisecondsSinceEpoch(ms);
  final month = time.month.toString().padLeft(2, '0');
  final day = time.day.toString().padLeft(2, '0');
  return '$month-$day ${_formatClock(ms)}';
}

String _formatSessionDuration(TogetherSessionRecord record) {
  final diff = record.endedAtMs - record.startedAtMs;
  if (diff <= 0) return '';
  final totalMinutes = diff ~/ 60000;
  if (totalMinutes < 1) return '<1min';
  final hours = totalMinutes ~/ 60;
  final minutes = totalMinutes % 60;
  if (hours > 0) return '${hours}h${minutes}m';
  return '${minutes}min';
}
