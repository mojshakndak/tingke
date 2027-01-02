import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/design/components/app_slider.dart';
import '../providers/player_provider.dart';

/// 播放页的进度条 + 时间显示。
///
/// 单独持有 1 秒定时器只重建这一小块，父级不再因为进度刷新而每秒重建
/// 整个页面（封面轮播、按钮、动画层都保持不动）。竖屏播放页和横屏布局共用它。
class PlayerProgressBar extends ConsumerStatefulWidget {
  const PlayerProgressBar({super.key});

  @override
  ConsumerState<PlayerProgressBar> createState() => _PlayerProgressBarState();
}

class _PlayerProgressBarState extends ConsumerState<PlayerProgressBar> {
  bool _isSeeking = false;
  Timer? _positionTimer;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;

  @override
  void initState() {
    super.initState();
    _syncFromProvider();
    _positionTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      _syncFromProvider(notify: true);
    });
  }

  @override
  void dispose() {
    _positionTimer?.cancel();
    super.dispose();
  }

  void _syncFromProvider({bool notify = false}) {
    if (_isSeeking) return;
    final playerState = ref.read(playerProvider);
    final newPos = playerState.position;
    final newDur = playerState.duration;
    if (newPos == _position && newDur == _duration) return;
    if (notify) {
      if (!mounted) return;
      setState(() {
        _position = newPos;
        _duration = newDur;
      });
      return;
    }
    _position = newPos;
    _duration = newDur;
  }

  String _formatDuration(Duration d) {
    final minutes = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    final notifier = ref.read(playerProvider.notifier);
    final position = _position;
    final duration = _duration;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppSlider(
          value: duration.inMilliseconds > 0
              ? position.inMilliseconds.toDouble().clamp(
                  0,
                  duration.inMilliseconds.toDouble(),
                )
              : 0,
          max: duration.inMilliseconds > 0
              ? duration.inMilliseconds.toDouble()
              : 1,
          onChangeStart: (_) {
            setState(() => _isSeeking = true);
          },
          onChanged: (v) {
            setState(() {
              _position = Duration(milliseconds: v.toInt());
            });
          },
          onChangeEnd: (v) {
            final target = Duration(milliseconds: v.toInt());
            setState(() {
              _isSeeking = false;
              _position = target;
            });
            unawaited(notifier.seek(target));
          },
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                _formatDuration(position),
                style: const TextStyle(fontSize: 12),
              ),
              Text(
                _formatDuration(duration),
                style: const TextStyle(fontSize: 12),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
