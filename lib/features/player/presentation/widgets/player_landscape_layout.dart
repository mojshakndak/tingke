import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/widgets/song_cover.dart';
import '../../../../models/song.dart';
import '../providers/player_provider.dart';
import 'lyrics_display.dart';
import 'player_progress_bar.dart';

/// 横屏播放页：左侧上=播放列表封面条、下=旋转唱盘；右侧=歌词 + 底部进度条。
///
/// 封面条可以左右滑动；长按拿起一张封面拖到下方唱盘上松手即播放这首歌。
class PlayerLandscapeLayout extends ConsumerStatefulWidget {
  const PlayerLandscapeLayout({super.key});

  @override
  ConsumerState<PlayerLandscapeLayout> createState() =>
      _PlayerLandscapeLayoutState();
}

class _PlayerLandscapeLayoutState extends ConsumerState<PlayerLandscapeLayout>
    with SingleTickerProviderStateMixin {
  late final AnimationController _discSpin = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 18),
  );

  @override
  void initState() {
    super.initState();
    if (ref.read(playerProvider.select((s) => s.isPlaying))) {
      _discSpin.repeat();
    }
  }

  @override
  void dispose() {
    _discSpin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final song = ref.watch(playerProvider.select((s) => s.currentSong));
    final playlist = ref.watch(playerProvider.select((s) => s.playlist));
    final currentIndex = ref.watch(
      playerProvider.select((s) => s.currentIndex),
    );
    final isPlaying = ref.watch(playerProvider.select((s) => s.isPlaying));
    ref.listen<bool>(playerProvider.select((s) => s.isPlaying), (_, playing) {
      if (playing) {
        _discSpin.repeat();
      } else {
        _discSpin.stop();
      }
    });

    if (song == null) return const SizedBox.shrink();

    void playIndex(int index) {
      unawaited(ref.read(playerProvider.notifier).playAtIndex(index));
    }

    void togglePlay() {
      unawaited(ref.read(playerProvider.notifier).togglePlay());
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final leftWidth = (constraints.maxWidth * 0.42).clamp(160.0, 520.0);
        // 封面边长跟着左列宽度走（手机 ~74，平板 ~110）：封面条只占
        // 「封面 + 上下留白」这么高，剩下的高度全给唱盘，平板不再头重脚轻。
        final coverSize = (leftWidth * 0.22).clamp(56.0, 112.0).toDouble();
        final stripHeight = coverSize + 20;
        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: leftWidth,
                child: Column(
                  children: [
                    SizedBox(
                      height: stripHeight,
                      child: _PlaylistCoverStrip(
                        playlist: playlist,
                        currentIndex: currentIndex,
                        onPlayIndex: playIndex,
                        coverSize: coverSize,
                      ),
                    ),
                    Expanded(
                      child: _DiscDropZone(
                        song: song,
                        spin: _discSpin,
                        onDropIndex: playIndex,
                        isPlaying: isPlaying,
                        onTogglePlay: togglePlay,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  children: [
                    const Expanded(
                      child: LyricsDisplay(isVisible: true, billboard: true),
                    ),
                    const PlayerProgressBar(),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// 上半部分：播放列表封面横条。左右滑动浏览，长按拿起拖到唱盘上播放。
class _PlaylistCoverStrip extends StatelessWidget {
  const _PlaylistCoverStrip({
    required this.playlist,
    required this.currentIndex,
    required this.onPlayIndex,
    required this.coverSize,
  });

  final List<Song> playlist;
  final int currentIndex;
  final ValueChanged<int> onPlayIndex;
  final double coverSize;

  @override
  Widget build(BuildContext context) {
    if (playlist.isEmpty) return const SizedBox.shrink();
    return ListView.builder(
      key: const Key('landscape-cover-strip'),
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(vertical: 4),
      itemCount: playlist.length,
      itemBuilder: (context, index) {
        final song = playlist[index];
        final isCurrent = index == currentIndex;
        final cover = _CoverSquare(
          song: song,
          size: coverSize,
          highlighted: isCurrent,
        );
        // 横向 ListView 会把子项在交叉轴拉满（高度 = 整条高度），包一层 Center
        // 松开约束，封面才是正方形而不是竖长条。
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Center(
            child: LongPressDraggable<int>(
              data: index,
              delay: const Duration(milliseconds: 200),
              dragAnchorStrategy: pointerDragAnchorStrategy,
              feedback: _DragGhost(song: song, size: coverSize + 12),
              childWhenDragging: Opacity(opacity: 0.25, child: cover),
              child: GestureDetector(
                key: ValueKey('landscape-cover-$index'),
                onTap: () => onPlayIndex(index),
                child: Semantics(
                  label: song.name,
                  button: true,
                  selected: isCurrent,
                  child: cover,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// 正方形封面：圆角裁切 + 当前歌曲主色描边。
class _CoverSquare extends StatelessWidget {
  const _CoverSquare({
    required this.song,
    required this.size,
    this.highlighted = false,
  });

  final Song song;
  final double size;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final radius = size * 0.24;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: highlighted ? cs.primary : Colors.transparent,
          width: 2,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius - 2),
        child: SongCover(url: song.coverUrl, size: size, radius: radius),
      ),
    );
  }
}

class _DragGhost extends StatelessWidget {
  const _DragGhost({required this.song, required this.size});

  final Song song;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: _CoverSquare(song: song, size: size),
    );
  }
}

/// 下半部分：唱片机。唱片同时是拖拽落点——点唱片切换播放/暂停，
/// 播放时唱臂转到唱片上，暂停时抬回右上角。
class _DiscDropZone extends StatelessWidget {
  const _DiscDropZone({
    required this.song,
    required this.spin,
    required this.onDropIndex,
    required this.isPlaying,
    required this.onTogglePlay,
  });

  final Song song;
  final Animation<double> spin;
  final ValueChanged<int> onDropIndex;
  final bool isPlaying;
  final VoidCallback onTogglePlay;

  /// 唱臂停靠（离开唱片）和落在唱片上的角度（弧度，绕枢轴顺时针为正）。
  static const double _armParkedAngle = 1.25;
  static const double _armPlayingAngle = 2.38;

  @override
  Widget build(BuildContext context) {
    return DragTarget<int>(
      key: const Key('landscape-disc-drop-zone'),
      onAcceptWithDetails: (details) => onDropIndex(details.data),
      builder: (context, candidate, rejected) {
        final hovering = candidate.isNotEmpty;
        return LayoutBuilder(
          builder: (context, constraints) {
            final side = math.min(constraints.maxWidth, constraints.maxHeight);
            // 唱片机只占可用区域的一部分（原先几乎撑满，太大）。
            final deckSize = (side * 0.80).clamp(120.0, 360.0).toDouble();
            final recordSize = deckSize * 0.74;
            final pivot = Offset(deckSize * 0.90, deckSize * 0.12);
            final armLength = deckSize * 0.27;
            return Center(
              child: SizedBox(
                width: deckSize,
                height: deckSize,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(child: _DeckPlate(highlighted: hovering)),
                    Positioned.fill(
                      child: Center(
                        child: AnimatedScale(
                          scale: hovering ? 1.05 : 1.0,
                          duration: const Duration(milliseconds: 160),
                          curve: Curves.easeOut,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: onTogglePlay,
                            child: RotationTransition(
                              turns: spin,
                              child: RepaintBoundary(
                                child: _Disc(
                                  key: const Key('landscape-disc'),
                                  song: song,
                                  size: recordSize,
                                  highlighted: hovering,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    // 唱臂：播放时转到唱片上，暂停时回到停靠位。
                    Positioned(
                      left: pivot.dx,
                      top: pivot.dy - 6,
                      child: TweenAnimationBuilder<double>(
                        tween: Tween<double>(
                          begin: _armParkedAngle,
                          end: isPlaying ? _armPlayingAngle : _armParkedAngle,
                        ),
                        duration: const Duration(milliseconds: 420),
                        curve: Curves.easeOutCubic,
                        builder: (context, angle, child) => Transform.rotate(
                          angle: angle,
                          alignment: Alignment.centerLeft,
                          child: child,
                        ),
                        child: _Tonearm(length: armLength),
                      ),
                    ),
                    // 枢轴盖在唱臂根部上。
                    Positioned(
                      left: pivot.dx - 11,
                      top: pivot.dy - 11,
                      child: const _TonearmPivot(),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

/// 唱片机底盘。
class _DeckPlate extends StatelessWidget {
  const _DeckPlate({required this.highlighted});

  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: dark
              ? const [Color(0xFF1D2228), Color(0xFF11151A)]
              : const [Color(0xFFF4F6F9), Color(0xFFDCE2EA)],
        ),
        border: Border.all(
          color: highlighted
              ? cs.primary
              : Colors.white.withValues(alpha: dark ? 0.08 : 0.65),
          width: highlighted ? 2 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? 0.45 : 0.16),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
    );
  }
}

/// 唱臂：一根杆 + 末端的唱头。
class _Tonearm extends StatelessWidget {
  const _Tonearm({required this.length});

  final double length;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final rod = dark ? const Color(0xFFB9C1CC) : const Color(0xFF8E98A6);
    final head = dark ? const Color(0xFFE3E8EF) : const Color(0xFF3C4652);
    return SizedBox(
      width: length,
      height: 12,
      child: Row(
        children: [
          Expanded(
            child: Container(
              height: 4,
              decoration: BoxDecoration(
                color: rod,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          Container(
            width: 14,
            height: 12,
            decoration: BoxDecoration(
              color: head,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
        ],
      ),
    );
  }
}

/// 唱臂枢轴。
class _TonearmPivot extends StatelessWidget {
  const _TonearmPivot();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: 22,
      height: 22,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: dark ? const Color(0xFF2A3038) : const Color(0xFFB9C2CE),
        border: Border.all(color: cs.primary.withValues(alpha: 0.55), width: 2),
      ),
    );
  }
}

/// 黑胶唱片：外圈沟槽 + 中心专辑封面标签 + 中心孔。
class _Disc extends StatelessWidget {
  const _Disc({
    super.key,
    required this.song,
    required this.size,
    required this.highlighted,
  });

  final Song song;
  final double size;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final vinyl = dark ? const Color(0xFF0B0D10) : const Color(0xFF14161A);
    final shine = Color.lerp(vinyl, Colors.white, 0.12)!;
    final coverSize = size * 0.52;
    return SizedBox(
      width: size,
      height: size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: SweepGradient(
            colors: [vinyl, shine, vinyl, vinyl, shine, vinyl],
            stops: const [0.0, 0.12, 0.26, 0.55, 0.72, 0.88],
          ),
          border: Border.all(
            color: highlighted
                ? cs.primary
                : cs.primary.withValues(alpha: 0.28),
            width: highlighted ? 3 : 2,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: dark ? 0.45 : 0.22),
              blurRadius: 22,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned.fill(
              child: CustomPaint(
                painter: _VinylGroovePainter(
                  color: Colors.white.withValues(alpha: 0.14),
                  labelSize: coverSize,
                ),
              ),
            ),
            ClipOval(
              child: SizedBox(
                width: coverSize,
                height: coverSize,
                child: SongCover(
                  url: song.coverUrl,
                  size: coverSize,
                  radius: 0,
                ),
              ),
            ),
            Container(
              width: size * 0.05,
              height: size * 0.05,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: vinyl,
                border: Border.all(color: Colors.white.withValues(alpha: 0.35)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 唱片沟槽：在中心标签和唱片边缘之间画几圈细线。
class _VinylGroovePainter extends CustomPainter {
  const _VinylGroovePainter({required this.color, required this.labelSize});

  final Color color;
  final double labelSize;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final outer = size.shortestSide / 2;
    final inner = labelSize / 2;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = color;
    const grooves = 7;
    for (var i = 0; i < grooves; i++) {
      final t = (i + 1) / (grooves + 1);
      canvas.drawCircle(center, inner + (outer - inner) * t, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _VinylGroovePainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.labelSize != labelSize;
}
