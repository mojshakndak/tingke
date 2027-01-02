import 'dart:ui';

import 'package:flutter/material.dart';

import 'design_style.dart';
import 'design_tokens.dart';

/// A functional-layer glass surface.
///
/// ## Why this widget exists
///
/// Before the 2026-12-11 redesign, every glass surface hand-rolled its own
/// `ClipRRect + BackdropFilter` with its own sigma, tint alpha and shadow, so
/// the mini player, the nav capsule and the player page each looked slightly
/// different and nobody could answer "how many backdrops are on screen".
///
/// This widget owns the three rules that keep glass usable:
///
/// 1. **Budget** — at most [maxBackdrops] blurred surfaces are mounted at once;
///    later ones quietly fall back to a tinted fill (no blur). Impeller has to
///    sample the whole backdrop per surface, so three or four of them is where
///    low-end Android starts dropping frames. The budget covers the floating
///    chrome (navigation capsule + mini player) plus one modal plate such as a
///    bottom sheet — see [maxBackdrops].
/// 2. **Degradation** — flat style, "reduce motion", a platform without shader
///    support (Windows takes the opaque path on purpose) and the budget being
///    exhausted all produce the *same* opaque/tinted look, so a screenshot can
///    never show a half-applied material.
/// 3. **Containment** — the blur is always clipped to [borderRadius] (an
///    unclipped `BackdropFilter` filters the whole parent) and the content is
///    wrapped in a `RepaintBoundary`, so a 60 fps child (progress ring, lyrics)
///    does not force the backdrop to be re-sampled every frame.
///
/// ## iOS-style frosted glass
///
/// [frosted] lets a floating layer opt into the same blur even while the theme
/// is [DesignStyle.flat] (the flat theme only controls page *content* cards,
/// which must stay cheap). [saturation] adds the "brighter than life" boost
/// UIKit's blur views have, and a [BackdropGroup] ancestor makes sibling
/// surfaces share one backdrop read (navigation capsule + mini player).
class GlassSurface extends StatefulWidget {
  final Widget child;
  final BorderRadiusGeometry borderRadius;

  /// Blur radius. Defaults to the token value for the active style.
  final double? sigma;

  /// Fill drawn *inside* the filter. Defaults to the token tint.
  final Color? tint;

  /// 1 dp rim + inner highlight. Defaults to `tokens.rimWidth > 0`.
  final bool? rim;

  /// Shadow under the surface.
  final List<BoxShadow>? shadows;

  /// Test seam: force the blurred path on/off.
  final bool? blurOverride;

  /// Stable key for the blurred branch (tests assert its absence when the
  /// budget or the platform degrades the surface).
  final Key? blurredKey;

  /// 是否无视 [DesignTokens.glass] 开关启用真磨砂（iOS 风格悬浮层）。
  ///
  /// `tokens.glass` 是整套 Miuix 玻璃语言的开关（半径、填充、rim 一起换）。
  /// 底部导航胶囊、迷你播放器、弹层这类悬浮层在 flat 主题下也要读作玻璃，
  /// 但不该连带改掉页面里的卡片材质，所以由这个参数单独放开门槛。
  /// 减弱动效、平台 shader 能力、模糊预算三条护栏仍然全部生效。
  final bool frosted;

  /// 模糊之后对背景做的饱和度增益（1.0 = 不处理）。
  ///
  /// iOS 的毛玻璃会把背景颜色提饱和，所以玻璃下方是「透亮的色块」而不是
  /// 灰蒙蒙一片。用颜色矩阵乘在模糊结果上（`ImageFilter.compose`）。
  final double saturation;

  /// 不能模糊时（减弱动效 / 无 shader / 预算用尽）改用的填充色。
  ///
  /// 默认沿用 [tint]。弹层这类需要高对比的层可传不透明色：半透明 tint 在
  /// 降级时会露出清晰背景，既不像玻璃也不易读；不透明裁片至少是可用外观。
  final Color? fallbackTint;

  /// 磨砂颗粒的强度（0 = 无颗粒）。叠在 tint 之上、内容之下，只在模糊生效
  /// 时出现（降级成纯色时加颗粒只会像脏了）。
  ///
  /// 纹理来自 [grainAsset]，按设备像素 1:1 平铺；[DecorationImage.opacity]
  /// 直接吃这个值，所以 0.3 左右就是「明显但不抢内容」的颗粒。
  final double grain;

  const GlassSurface({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(28)),
    this.sigma,
    this.tint,
    this.rim,
    this.shadows,
    this.blurOverride,
    this.blurredKey,
    this.frosted = false,
    this.saturation = 1.0,
    this.fallbackTint,
    this.grain = 0,
  });

  /// 磨砂颗粒纹理（128x128 RGBA 噪声）。见 [grain]。
  static const String grainAsset = 'assets/textures/frosted_grain.png';

  /// Hard budget: the floating chrome (navigation capsule + mini player) plus
  /// one modal plate (a bottom sheet). Everything else is tinted. Was 2 before
  /// the iOS frosted layer landed; the modal sheet is the one addition, and it
  /// only ever appears while the page behind it is blocked by a barrier.
  static const int maxBackdrops = 3;

  /// 悬浮层在 flat 主题下没有 `tokens.backdropSigma`（flat 里是 0），调用方
  /// 忘了传 [sigma] 时用这个值，避免「开着磨砂却没有模糊」。
  static const double defaultFrostedSigma = 20;

  /// Number of currently mounted *blurred* surfaces. Public for tests so the
  /// budget can be asserted without inspecting the layer tree.
  static int mountedBlurredSurfaces = 0;

  @visibleForTesting
  static void resetBudgetForTest() => mountedBlurredSurfaces = 0;

  @override
  State<GlassSurface> createState() => _GlassSurfaceState();
}

class _GlassSurfaceState extends State<GlassSurface> {
  bool _reserved = false;
  bool _useBlur = false;

  // NOTE (2026-12-11, component suite): no `initState` override.
  //
  // [_resolve] reads `DesignTokens.of(context)` (i.e. `Theme.of`) and
  // `MediaQuery.maybeDisableAnimationsOf`. Calling it from `initState` triggers
  // "dependOnInheritedWidgetOfExactType was called before initState completed"
  // — a real exception in debug/profile, thrown on *every* mount of every glass
  // surface. The framework calls [didChangeDependencies] immediately after
  // `initState` and before the first build, so moving the call there reserves the
  // budget at exactly the same moment without touching inherited widgets too early.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(GlassSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    _resolve();
  }

  void _resolve() {
    final tokens = DesignTokens.of(context);
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final requested =
        widget.blurOverride ??
        ((tokens.glass || widget.frosted) && !reduceMotion && _supportsShader);
    if (requested && !_reserved) {
      if (GlassSurface.mountedBlurredSurfaces < GlassSurface.maxBackdrops) {
        GlassSurface.mountedBlurredSurfaces++;
        _reserved = true;
        _useBlur = true;
      } else {
        _useBlur = false;
      }
    } else if (!requested) {
      if (_reserved) {
        GlassSurface.mountedBlurredSurfaces--;
        _reserved = false;
      }
      _useBlur = false;
    }
  }

  /// `ImageFilter.isShaderFilterSupported` is false on the Windows embedder,
  /// which is exactly where the project already renders an opaque fallback.
  static bool get _supportsShader {
    try {
      return ImageFilter.isShaderFilterSupported;
    } catch (_) {
      return false;
    }
  }

  @override
  void dispose() {
    if (_reserved) {
      GlassSurface.mountedBlurredSurfaces--;
      _reserved = false;
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.of(context);
    final radius = widget.borderRadius;
    // 降级时半透明 tint 会露出清晰的背景（不像玻璃），换用调用方指定的
    // 不透明底色；没指定就保持原样，与改造前一致。
    final tint = _useBlur
        ? (widget.tint ?? tokens.glassTint)
        : (widget.fallbackTint ?? widget.tint ?? tokens.glassTint);
    final showRim = widget.rim ?? tokens.rimWidth > 0;

    Widget content = DecoratedBox(
      decoration: BoxDecoration(
        color: tint,
        borderRadius: radius,
        // 颗粒叠在 tint 上、内容下；只在模糊真的生效时才画。按设备像素
        // 1:1 平铺（默认 scale=1 会把 1 个噪声像素铺成 DPR 个物理像素，
        // 颗粒会粗成马赛克）。
        image: _useBlur && widget.grain > 0
            ? DecorationImage(
                image: const AssetImage(GlassSurface.grainAsset),
                repeat: ImageRepeat.repeat,
                opacity: widget.grain,
                scale: MediaQuery.devicePixelRatioOf(context),
                filterQuality: FilterQuality.low,
              )
            : null,
        border: showRim && _useBlur
            ? Border.all(color: tokens.glassRim, width: tokens.rimWidth)
            : null,
      ),
      child: widget.child,
    );

    if (_useBlur) {
      final sigma =
          widget.sigma ??
          (tokens.backdropSigma > 0
              ? tokens.backdropSigma
              : GlassSurface.defaultFrostedSigma);
      final blur = ImageFilter.blur(
        sigmaX: sigma,
        sigmaY: sigma,
        tileMode: TileMode.clamp,
      );
      final filter = widget.saturation == 1.0
          ? blur
          : ImageFilter.compose(
              outer: ColorFilter.matrix(_saturationMatrix(widget.saturation)),
              inner: blur,
            );
      // 同一帧里有两个磨砂层时（导航胶囊 + 迷你播放器），`BackdropGroup` 让
      // 它们共享一次背景采样，而不是各读一遍屏幕。没有祖先分组时退回普通
      // `BackdropFilter`，行为和以前完全一致。
      final grouped = BackdropGroup.of(context) != null;
      final blurred = grouped
          ? BackdropFilter.grouped(
              key: widget.blurredKey,
              filter: filter,
              child: content,
            )
          : BackdropFilter(
              key: widget.blurredKey,
              filter: filter,
              child: content,
            );
      content = ClipRRect(borderRadius: radius, child: blurred);
    }

    content = RepaintBoundary(child: content);

    final shadows = widget.shadows ?? DefaultShadow.forStyle(tokens);
    if (shadows.isEmpty) return content;
    return DecoratedBox(
      decoration: BoxDecoration(borderRadius: radius, boxShadow: shadows),
      child: content,
    );
  }
}

/// 饱和度矩阵，等价于 Filter Effects 规范的 `saturate(s)`。
///
/// 第 5 列（平移列）必须为 0：这里只做颜色缩放，不做提亮/压暗，否则会和
/// 半透明 tint 叠成两层亮度补偿，深色模式下背景会发灰。
List<double> _saturationMatrix(double s) {
  const lumR = 0.2126;
  const lumG = 0.7152;
  const lumB = 0.0722;
  final inv = 1 - s;
  final r = inv * lumR;
  final g = inv * lumG;
  final b = inv * lumB;
  return <double>[
    r + s,
    g,
    b,
    0,
    0,
    r,
    g + s,
    b,
    0,
    0,
    r,
    g,
    b + s,
    0,
    0,
    0,
    0,
    0,
    1,
    0,
  ];
}

/// Shadow presets shared by the two styles.
abstract final class DefaultShadow {
  DefaultShadow._();

  static List<BoxShadow> forStyle(DesignTokens tokens) {
    if (tokens.glass) {
      return <BoxShadow>[
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.18),
          blurRadius: 16,
          offset: const Offset(0, 6),
        ),
      ];
    }
    return const <BoxShadow>[
      BoxShadow(color: Color(0x14000000), blurRadius: 6, offset: Offset(0, 2)),
    ];
  }
}

/// Small helper so a caller can branch on the active style without importing
/// the provider (widgets stay testable in isolation).
bool isGlassStyle(BuildContext context) => DesignTokens.of(context).glass;

/// Same as [isGlassStyle] but usable where only a [DesignStyle] is available.
bool isGlass(DesignStyle style) => style == DesignStyle.glass;
