import 'package:flutter/material.dart';

import '../design_tokens.dart';
import '../glass_surface.dart';

/// 弹层磨砂分支的 key（降级为不透明裁片时不出现）。
const Key appSheetGlassBlurKey = Key('app-sheet-glass-blur');

/// Shows the redesign's bottom sheet.
///
/// ## Why this widget exists
///
/// Seven call sites opened a modal sheet with seven different combinations of
/// `showDragHandle`, `isScrollControlled`, a hand-drawn handle, a transparent
/// background or the theme's 28 dp top radius — and one of them passed
/// `useRootNavigator: false`, which paints the sheet *under* the floating chrome.
/// This wrapper fixes the four things that must agree:
///
/// 1. the sheet always goes to the **root** navigator by default (so the nav
///    capsule / mini player cannot cover it);
/// 2. the top radius is [DesignTokens.sheetRadius];
/// 3. the drag handle is drawn here from [DesignTokens.hairline] instead of by
///    `showDragHandle` (whose colour is a theme property neither token set owns);
/// 4. the height cap is a fraction of the viewport, applied *inside* the sheet so
///    a long list scrolls instead of pushing the handle off screen.
///
/// ## What differs between the two styles
///
/// * flat — an opaque [DesignTokens.overlay] plate with the flat top radius.
/// * glass — the same plate but translucent and backed by [GlassSurface] (blur +
///   tint), with a [DesignTokens.glassRim] rim drawn outside the blur clip so the
///   sheet keeps its edge when the backdrop budget is spent.
///
/// ## Invariants
///
/// * Built on [showModalBottomSheet]: the barrier, drag-to-dismiss and the
///   "dismissible" flag stay Material's behaviour.
/// * The handle is 4 dp tall but sits in a 24 dp band, so it can be grabbed.
Future<T?> showAppSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = true,
  bool showDragHandle = true,
  bool isDismissible = true,
  bool enableDrag = true,
  bool useRootNavigator = true,
  double maxHeightFactor = 0.9,
  String? barrierLabel,
}) {
  final tokens = DesignTokens.of(context);
  return showModalBottomSheet<T>(
    context: context,
    builder: (sheetContext) => _AppSheetBody(
      builder: builder,
      showDragHandle: showDragHandle,
      maxHeightFactor: maxHeightFactor,
    ),
    isScrollControlled: isScrollControlled,
    isDismissible: isDismissible,
    enableDrag: enableDrag,
    useRootNavigator: useRootNavigator,
    // The plate is painted by _AppSheetBody; letting the route paint one too
    // would put an opaque rectangle under the glass layer.
    backgroundColor: Colors.transparent,
    barrierColor: tokens.scrim,
    barrierLabel: barrierLabel,
    // Our handle is token-coloured and always in the same band.
    showDragHandle: false,
    clipBehavior: Clip.antiAlias,
  );
}

class _AppSheetBody extends StatelessWidget {
  const _AppSheetBody({
    required this.builder,
    required this.showDragHandle,
    required this.maxHeightFactor,
  });

  static const double _handleWidth = 40;
  static const double _handleHeight = 4;
  static const EdgeInsets _handlePadding = EdgeInsets.only(top: 12, bottom: 8);

  final WidgetBuilder builder;
  final bool showDragHandle;
  final double maxHeightFactor;

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.of(context);
    final shape = BorderRadius.vertical(
      top: Radius.circular(tokens.sheetRadius),
    );

    final content = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showDragHandle)
          Padding(
            padding: _handlePadding,
            child: Container(
              width: _handleWidth,
              height: _handleHeight,
              decoration: BoxDecoration(
                color: tokens.hairline,
                borderRadius: BorderRadius.circular(tokens.pillRadius),
              ),
            ),
          ),
        Flexible(child: builder(context)),
      ],
    );

    final capped = ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * maxHeightFactor,
      ),
      // NOTE (2026-12-11, player batch): the transparent Material is load-bearing,
      // not decorative. The plate below is a `DecoratedBox` with a background
      // colour, and a `ListTile` inside a sheet asserts
      // "ListTile background color or ink splashes may be invisible" whenever a
      // coloured `DecoratedBox` sits between it and the nearest `Material` — the
      // ink would be painted *behind* the plate. Every menu/chooser sheet puts
      // ListTiles here, so the plate needs its own ink plane.
      child: Material(type: MaterialType.transparency, child: content),
    );

    if (!tokens.glass) {
      final dark = Theme.of(context).brightness == Brightness.dark;
      // iOS 磨砂弹层：半透明填充 + 背景模糊，只在 flat 主题的悬浮层上开这一档。
      // 弹层打开时后面的页面被 barrier 压暗且不能滚动，所以多出来的这一次
      // 模糊只出现在静态场景里（见 GlassSurface.maxBackdrops）。
      final tint = tokens.overlay.withValues(alpha: dark ? 0.78 : 0.82);
      final rim = dark
          ? Colors.white.withValues(alpha: 0.16)
          : Colors.white.withValues(alpha: 0.60);
      return SafeArea(
        top: false,
        child: Container(
          foregroundDecoration: BoxDecoration(
            borderRadius: shape,
            border: Border.all(color: rim),
          ),
          child: GlassSurface(
            borderRadius: shape,
            sigma: 24,
            frosted: true,
            saturation: 1.5,
            tint: tint,
            // 降级（减弱动效 / 无 shader / 预算用尽）时回到不透明裁片：没有
            // 模糊的半透明填充会变成「透字的纸」，列表文字读不清。
            fallbackTint: tokens.overlay,
            rim: false,
            shadows: const <BoxShadow>[],
            blurredKey: appSheetGlassBlurKey,
            child: capped,
          ),
        ),
      );
    }

    return SafeArea(
      top: false,
      child: Container(
        // Rim above the child for the same reason as AppSurface: the glass fill
        // would otherwise tint the border and hide it.
        foregroundDecoration: BoxDecoration(
          borderRadius: shape,
          border: Border.all(color: tokens.glassRim, width: tokens.rimWidth),
        ),
        child: GlassSurface(
          borderRadius: shape,
          tint: tokens.overlay,
          rim: false,
          shadows: const <BoxShadow>[],
          child: capped,
        ),
      ),
    );
  }
}
