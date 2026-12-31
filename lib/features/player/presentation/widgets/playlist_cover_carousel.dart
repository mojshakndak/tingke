import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/widgets/song_cover.dart';
import '../../../../models/song.dart';

/// 播放页中间的大封面轮播（Cover Flow 风格）。
///
/// 画面中始终最多出现 5 张封面：当前歌曲居中且最大；左右各一张稍小并向内倾斜；
/// 最外侧两张的中心正好落在轮播区域左右边缘，因此只露出一半并被裁剪。
/// 左右拖动可切换歌曲，松手后吸附到最近一张；点击侧边封面也可直接切过去。
class PlaylistCoverCarousel extends StatefulWidget {
  const PlaylistCoverCarousel({
    super.key,
    required this.songs,
    required this.currentIndex,
    required this.onSongSelected,
  });

  final List<Song> songs;
  final int currentIndex;
  final ValueChanged<int> onSongSelected;

  @override
  State<PlaylistCoverCarousel> createState() => _PlaylistCoverCarouselState();
}

class _PlaylistCoverCarouselState extends State<PlaylistCoverCarousel>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
  );
  double _dragOffset = 0;
  double _slotWidth = 0;
  double _animFrom = 0;
  double _animTo = 0;
  int? _pendingTarget;

  /// 拖动时每帧都会重建 5 张封面，但封面本身（`SongCover` → `CachedNetworkImage`）
  /// 只跟歌曲与尺寸有关。缓存同一实例让 Flutter 跳过它的重建，拖动时只更新
  /// 位置/透明度/缩放，帧耗时更稳定。
  final Map<int, Widget> _coverCache = <int, Widget>{};
  final Map<int, String> _coverCacheKeys = <int, String>{};

  int get _safeIndex => widget.songs.isEmpty
      ? 0
      : widget.currentIndex.clamp(0, widget.songs.length - 1);

  @override
  void initState() {
    super.initState();
    _animation.addListener(_handleAnimationTick);
    _animation.addStatusListener(_handleAnimationStatus);
  }

  @override
  void didUpdateWidget(covariant PlaylistCoverCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.currentIndex != oldWidget.currentIndex ||
        widget.songs.length != oldWidget.songs.length) {
      _animation.stop();
      _dragOffset = 0;
      _pendingTarget = null;
    }
    if (!identical(widget.songs, oldWidget.songs) ||
        widget.songs.length != oldWidget.songs.length) {
      _coverCache.clear();
      _coverCacheKeys.clear();
    }
  }

  Widget _cachedCover(int index, Song song, double size) {
    final cacheKey = '${song.id}|${song.platform.name}|${song.coverUrl}|$size';
    final cached = _coverCache[index];
    if (cached != null && _coverCacheKeys[index] == cacheKey) return cached;
    final cover = SongCover(url: song.coverUrl, size: size, radius: 20);
    _coverCache[index] = cover;
    _coverCacheKeys[index] = cacheKey;
    return cover;
  }

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  void _handleAnimationTick() {
    final curved = Curves.easeOutCubic.transform(_animation.value);
    setState(() {
      _dragOffset = _animFrom + (_animTo - _animFrom) * curved;
    });
  }

  void _handleAnimationStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    final target = _pendingTarget;
    _pendingTarget = null;
    if (target != null && target != widget.currentIndex) {
      widget.onSongSelected(target);
      // 保持偏移量，让目标封面继续居中，直到父级把 currentIndex 更新过来。
    } else if (mounted) {
      setState(() => _dragOffset = 0);
    }
  }

  void _animateTo(double target, {int? commitIndex}) {
    _animFrom = _dragOffset;
    _animTo = target;
    _pendingTarget = commitIndex;
    _animation.forward(from: 0);
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    if (_slotWidth <= 0) return;
    _animation.stop();
    var next = _dragOffset - details.delta.dx / _slotWidth;
    final base = _safeIndex + next;
    final minBase = 0.0;
    final maxBase = (widget.songs.length - 1).toDouble();
    if (base < minBase) {
      next += (minBase - base) * 0.65;
    } else if (base > maxBase) {
      next -= (base - maxBase) * 0.65;
    }
    setState(() => _dragOffset = next);
  }

  void _handleDragEnd(DragEndDetails details) {
    if (widget.songs.length <= 1) {
      if (_dragOffset != 0) _animateTo(0);
      return;
    }
    final velocity = details.primaryVelocity ?? 0;
    var delta = 0;
    if (_dragOffset > 0.2 || velocity < -260) {
      delta = 1;
    } else if (_dragOffset < -0.2 || velocity > 260) {
      delta = -1;
    }
    final target = (_safeIndex + delta).clamp(0, widget.songs.length - 1);
    if (target == _safeIndex) {
      _animateTo(0);
      return;
    }
    _animateTo((target - _safeIndex).toDouble(), commitIndex: target);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.songs.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = constraints.maxHeight;
        if (width <= 0 || height <= 0) return const SizedBox.shrink();
        final slot = width * 0.25;
        _slotWidth = slot;
        final baseSize = math.min(width * 0.62, height * 0.82);
        final base = _safeIndex + _dragOffset;
        final cs = Theme.of(context).colorScheme;
        final dark = Theme.of(context).brightness == Brightness.dark;

        final entries = <_CoverEntry>[];
        final minIndex = math.max(0, base.floor() - 2);
        final maxIndex = math.min(widget.songs.length - 1, base.ceil() + 2);
        for (var i = minIndex; i <= maxIndex; i++) {
          final d = i - base;
          final absD = d.abs();
          if (absD > 2.45) continue;
          entries.add(_CoverEntry(index: i, distance: d));
        }
        // 远的先画、近的后画，保证中心封面始终压在最上层。
        entries.sort((a, b) => b.distance.abs().compareTo(a.distance.abs()));

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragUpdate: _handleDragUpdate,
          onHorizontalDragEnd: _handleDragEnd,
          child: ClipRect(
            key: const Key('player_cover_carousel'),
            child: Stack(
              alignment: Alignment.center,
              clipBehavior: Clip.hardEdge,
              children: [
                for (final entry in entries)
                  _buildCover(
                    context,
                    entry: entry,
                    slot: slot,
                    baseSize: baseSize,
                    cs: cs,
                    dark: dark,
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildCover(
    BuildContext context, {
    required _CoverEntry entry,
    required double slot,
    required double baseSize,
    required ColorScheme cs,
    required bool dark,
  }) {
    final d = entry.distance;
    final absD = d.abs();
    final clampedD = d.clamp(-2.0, 2.0);
    final scale = 1.0 - absD.clamp(0.0, 2.0) * 0.26;
    final opacity = (1.0 - absD.clamp(0.0, 2.0) * 0.15).clamp(0.55, 1.0);
    final isCenter = absD < 0.5;
    final song = widget.songs[entry.index];

    final transform = Matrix4.identity()
      ..setEntry(3, 2, 0.0014)
      ..translateByDouble(d * slot, 0.0, -absD * 26.0, 1.0)
      ..rotateY(clampedD * 0.38)
      ..scaleByDouble(scale, scale, scale, 1.0);

    final cover = Container(
      key: isCenter
          ? const ValueKey('player_cover_current')
          : ValueKey('player_cover_${entry.index}'),
      width: baseSize,
      height: baseSize,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: isCenter
              ? cs.primary.withValues(alpha: 0.85)
              : Colors.white.withValues(alpha: dark ? 0.22 : 0.7),
          width: isCenter ? 2 : 1,
        ),
        boxShadow: isCenter
            ? [
                BoxShadow(
                  color: cs.primary.withValues(alpha: dark ? 0.42 : 0.30),
                  blurRadius: 26,
                  spreadRadius: 1,
                ),
                BoxShadow(
                  color: Colors.black.withValues(alpha: dark ? 0.40 : 0.16),
                  blurRadius: 18,
                  offset: const Offset(0, 10),
                ),
              ]
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: dark ? 0.34 : 0.14),
                  blurRadius: 14,
                  offset: const Offset(0, 8),
                ),
              ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: _cachedCover(entry.index, song, baseSize),
      ),
    );

    return Transform(
      alignment: Alignment.center,
      transform: transform,
      child: Opacity(
        opacity: opacity,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: isCenter ? null : () => widget.onSongSelected(entry.index),
          child: Semantics(
            label: song.name,
            button: true,
            selected: isCenter,
            // 封面位图与阴影独立成层：拖动时只更新变换与透明度，不重新光栅化封面。
            child: RepaintBoundary(child: cover),
          ),
        ),
      ),
    );
  }
}

class _CoverEntry {
  const _CoverEntry({required this.index, required this.distance});

  final int index;
  final double distance;
}
