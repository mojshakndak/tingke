import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

/// 听刻液态玻璃风格的基础组件（目前用于发现页与设置页框架，后续推广到全应用）。

/// 柔和极光背景：为上层玻璃面板提供可被模糊/折射的色彩。
class TingkeAuroraBackdrop extends StatelessWidget {
  const TingkeAuroraBackdrop({super.key});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return RepaintBoundary(
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: dark
                  ? const [
                      Color(0xFF06151B),
                      Color(0xFF0A1E2B),
                      Color(0xFF11142A),
                    ]
                  : const [
                      Color(0xFFE6F7F4),
                      Color(0xFFEEF1FF),
                      Color(0xFFFCEFF6),
                    ],
            ),
          ),
          child: Stack(
            children: [
              Positioned(
                top: -100,
                left: -70,
                child: _GlowBlob(
                  size: 310,
                  colors: dark
                      ? const [Color(0x770B7A75), Color(0x000B7A75)]
                      : const [Color(0x660B7A75), Color(0x000B7A75)],
                ),
              ),
              Positioned(
                top: 110,
                right: -110,
                child: _GlowBlob(
                  size: 330,
                  colors: dark
                      ? const [Color(0x663B5BFF), Color(0x003B5BFF)]
                      : const [Color(0x558C9BFF), Color(0x008C9BFF)],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GlowBlob extends StatelessWidget {
  const _GlowBlob({required this.size, required this.colors});

  final double size;
  final List<Color> colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(colors: colors),
      ),
    );
  }
}

/// 液态玻璃面板：背景模糊 + 半透明渐变填充 + 细高光描边 + 柔和投影。
class TingkeGlassPanel extends StatelessWidget {
  const TingkeGlassPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.margin,
    this.radius = 28,
    this.blurSigma = 22,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final double radius;
  final double blurSigma;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fill = dark
        ? Colors.white.withValues(alpha: 0.075)
        : Colors.white.withValues(alpha: 0.46);
    final shape = BorderRadius.circular(radius);
    // 独立成层：面板内容变化（文字、进度等）时不会连带重录背景模糊。
    final panel = RepaintBoundary(
      child: DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: shape,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? 0.36 : 0.10),
            blurRadius: 26,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: shape,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: shape,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [fill, fill.withValues(alpha: fill.a * 0.72)],
              ),
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: shape,
                border: Border.all(
                  color: Colors.white.withValues(alpha: dark ? 0.16 : 0.62),
                  width: 1,
                ),
              ),
              child: Padding(padding: padding, child: child),
            ),
          ),
        ),
      ),
      ),
    );
    if (margin == null) return panel;
    return Padding(padding: margin!, child: panel);
  }
}

/// 圆形玻璃图标（展示用）。
class TingkeGlassCircleIcon extends StatelessWidget {
  const TingkeGlassCircleIcon({
    super.key,
    required this.icon,
    this.size = 44,
    this.iconSize = 22,
  });

  final IconData icon;
  final double size;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final cs = Theme.of(context).colorScheme;
    final shape = BorderRadius.circular(size / 2);
    return RepaintBoundary(
      child: SizedBox(
        width: size,
        height: size,
        child: ClipRRect(
          borderRadius: shape,
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: dark
                    ? Colors.white.withValues(alpha: 0.10)
                    : Colors.white.withValues(alpha: 0.55),
                border: Border.all(
                  color: Colors.white.withValues(alpha: dark ? 0.2 : 0.75),
                ),
              ),
              child: Icon(icon, size: iconSize, color: cs.primary),
            ),
          ),
        ),
      ),
    );
  }
}

/// 圆形玻璃按钮（可点击，带水波纹与语义标签）。
class TingkeGlassCircleButton extends StatelessWidget {
  const TingkeGlassCircleButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.size = 48,
    this.iconSize = 24,
  });

  final IconData icon;
  final VoidCallback onPressed;
  final String? tooltip;
  final double size;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final cs = Theme.of(context).colorScheme;
    final shape = BorderRadius.circular(size / 2);
    Widget button = RepaintBoundary(
      child: SizedBox(
      width: size,
      height: size,
      child: ClipRRect(
        borderRadius: shape,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: dark
                  ? Colors.white.withValues(alpha: 0.10)
                  : Colors.white.withValues(alpha: 0.55),
              border: Border.all(
                color: Colors.white.withValues(alpha: dark ? 0.2 : 0.75),
              ),
            ),
            child: Material(
              color: Colors.transparent,
              shape: const CircleBorder(),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onPressed,
                customBorder: const CircleBorder(),
                child: Icon(icon, size: iconSize, color: cs.primary),
              ),
            ),
          ),
        ),
      ),
      ),
    );
    if (tooltip != null) {
      button = Tooltip(message: tooltip!, child: button);
    }
    return button;
  }
}

/// 渐变圆角图标徽章（卡片标题左侧）。
class TingkeGlassIconBadge extends StatelessWidget {
  const TingkeGlassIconBadge({super.key, required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            cs.primary.withValues(alpha: 0.92),
            const Color(0xFF4F7BFF).withValues(alpha: 0.86),
          ],
        ),
        boxShadow: [
          BoxShadow(
            color: cs.primary.withValues(alpha: 0.28),
            blurRadius: 12,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Icon(icon, color: Colors.white, size: 19),
    );
  }
}
