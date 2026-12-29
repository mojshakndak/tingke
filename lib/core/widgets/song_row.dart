import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/download/presentation/widgets/download_button.dart';
import '../../features/library/presentation/providers/likes_provider.dart';
import '../../models/song.dart';
import '../../l10n/l10n.dart';
import '../theme/app_radius.dart';
import '../theme/app_text.dart';
import '../theme/platform_accent.dart';
import '../utils/snackbar_helper.dart';
import '../../tingke/l10n/tingke_strings.dart';
import 'platform_badge.dart';
import 'song_cover.dart';

/// The phone app's song row.
///
/// Fourteen pages had grown their own copy: leading index 28/32/34/40, cover
/// 40/46/48, title 14/15/16, trailing "download / more / nothing", and only some
/// of them offered a long-press menu. The differences were never intentional.
///
/// This widget owns the *layout*; the caller owns behaviour ([onTap],
/// [onLongPress]) and may replace the trailing area. Everything visual comes
/// from the shared tokens, so a future restyle is one edit.
class SongRow extends StatelessWidget {
  final Song song;

  /// 1-based position shown before the cover. Null hides the column entirely
  /// (search results, queue previews).
  final int? index;

  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// Right-hand actions. Defaults to nothing — a row with no actions should not
  /// look different from one that has them.
  final List<Widget> trailing;

  /// Replaces the network cover (local files render from disk).
  final Widget? leadingCover;

  /// 44 dp by default; list pages that show more text use 40.
  final double coverSize;

  /// Highlight for "this is the track that is playing".
  final bool isCurrent;

  /// Uses the account page's inset glass-card treatment.
  final bool glassStyle;

  /// Optional ranking colour for the leading position.
  final Color? indexColor;

  /// Multi-select / batch highlight.
  final bool selected;

  /// When true a leading selection box is shown instead of the index.
  final bool selectionMode;
  final bool checkValue;
  final ValueChanged<bool?>? onChecked;

  /// Extra line under the artist (album name, listened time …).
  final String? secondaryLabel;

  /// Small glyph drawn right after the cover (an "equalizer" marker for the
  /// currently playing row, a pin, an offline badge …).
  ///
  /// The queue page used to place its equalizer glyph at the row's leading
  /// edge; keeping a slot here lets it stay next to the cover instead of being
  /// pushed to the trailing cluster.
  final Widget? leadingBadge;

  /// Shows the platform chip in the subtitle line. Search mixes services so it
  /// turns this on; library pages do not need it.
  final bool showPlatformBadge;

  /// Adds a heart toggle at the end of the trailing area.
  final bool showLikeButton;

  const SongRow({
    super.key,
    required this.song,
    this.index,
    this.onTap,
    this.onLongPress,
    this.trailing = const <Widget>[],
    this.leadingCover,
    this.coverSize = 44,
    this.isCurrent = false,
    this.glassStyle = false,
    this.indexColor,
    this.selected = false,
    this.selectionMode = false,
    this.checkValue = false,
    this.onChecked,
    this.secondaryLabel,
    this.leadingBadge,
    this.showPlatformBadge = false,
    this.showLikeButton = false,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final accent = _accentOf(context, song);
    final cover =
        leadingCover ??
        SongCover(
          url: song.coverUrl,
          size: coverSize,
          radius: AppRadius.sm,
          accent: accent,
        );

    final subtitle = Row(
      children: [
        if (showPlatformBadge) ...[
          PlatformBadge(platform: song.platform, compact: true),
          const SizedBox(width: 6),
        ],
        Expanded(
          child: Text(
            song.artistNames,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            // `onSurfaceVariant` is the theme's secondary-text role; the app used
            // to paint artist names with `outline` (a border colour) on many
            // pages, which is why the most useful line in a row was the faintest.
            style: AppText.subtitle.copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
      ],
    );

    final rowRadius = glassStyle ? AppRadius.lgAll : AppRadius.smAll;
    final rowColor = selected
        ? scheme.primary.withValues(alpha: glassStyle ? 0.2 : 0.12)
        : isCurrent
        ? scheme.primary.withValues(alpha: glassStyle ? 0.14 : 0.08)
        : Colors.transparent;
    final row = Material(
      color: rowColor,
      borderRadius: rowRadius,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: rowRadius,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: 12,
            vertical: glassStyle ? 8 : 6,
          ),
          child: Row(
            children: [
              if (selectionMode) ...[
                Checkbox(
                  value: checkValue,
                  onChanged: onChecked,
                  visualDensity: VisualDensity.compact,
                ),
                const SizedBox(width: 4),
              ] else if (index != null) ...[
                SizedBox(
                  width: 20,
                  child: Text(
                    '$index',
                    textAlign: TextAlign.right,
                    style: AppText.caption.copyWith(
                      color: isCurrent
                          ? scheme.primary
                          : indexColor ?? scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              cover,
              if (leadingBadge != null) ...[
                const SizedBox(width: 6),
                leadingBadge!,
              ],
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      song.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.title.copyWith(
                        color: isCurrent || (glassStyle && selected)
                            ? scheme.primary
                            : scheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    subtitle,
                    if (secondaryLabel != null &&
                        secondaryLabel!.trim().isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        secondaryLabel!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.caption.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              ...trailing,
              if (showLikeButton) SongRowLikeButton(song: song),
            ],
          ),
        ),
      ),
    );

    if (!glassStyle) return row;

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final lit = isCurrent || selected;
    // Keep the cards mostly opaque: the ambient wash shows through at the
    // edges, but song titles and secondary labels never compete with it.
    final fill = isDark ? scheme.surfaceContainerHigh : scheme.surface;
    final rimColor = lit
        ? scheme.primary.withValues(alpha: isDark ? 0.62 : 0.52)
        : scheme.outlineVariant.withValues(alpha: isDark ? 0.34 : 0.62);
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        borderRadius: rowRadius,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            fill.withValues(alpha: isDark ? 0.80 : 0.88),
            fill.withValues(alpha: isDark ? 0.64 : 0.70),
          ],
        ),
        border: Border.all(color: rimColor),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.24 : 0.07),
            blurRadius: isDark ? 16 : 12,
            offset: Offset(0, isDark ? 5 : 3),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: rowRadius,
        child: Stack(
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Colors.white.withValues(alpha: isDark ? 0.10 : 0.50),
                        Colors.white.withValues(alpha: isDark ? 0.03 : 0.16),
                        Colors.transparent,
                      ],
                      stops: const [0, 0.26, 0.62],
                    ),
                  ),
                ),
              ),
            ),
            if (isCurrent)
              Positioned(
                left: 0,
                top: 12,
                bottom: 12,
                width: 3,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: scheme.primary,
                    borderRadius: const BorderRadius.horizontal(
                      right: Radius.circular(AppRadius.pill),
                    ),
                  ),
                ),
              ),
            row,
          ],
        ),
      ),
    );
  }
}

/// The frosted backdrop behind the account page's song lists.
///
/// A soft, static colour wash gives the translucent row cards something to
/// actually blur. One [BackdropFilter] is mounted for the whole viewport (never
/// per row); the cards and their scrolling content are painted above it, so
/// scrolling does not repeatedly re-filter the rows themselves. On platforms
/// without shader-filter support, or when the user disables animations, the
/// same wash is shown without the blur instead of changing the card material.
class SongListGlassBackdrop extends StatelessWidget {
  const SongListGlassBackdrop({
    super.key,
    required this.child,
    this.blurOverride,
  });

  final Widget child;

  /// Test seam: force the blurred path on or off for the viewport.
  @visibleForTesting
  final bool? blurOverride;

  static const double _blurSigma = 18;

  static bool get _supportsShader {
    try {
      return ui.ImageFilter.isShaderFilterSupported;
    } catch (_) {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final useBlur = blurOverride ?? (!reduceMotion && _supportsShader);
    return ClipRect(
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                child: _SongListAmbientWash(scheme: scheme, isDark: isDark),
              ),
            ),
          ),
          if (useBlur)
            Positioned.fill(
              child: IgnorePointer(
                child: BackdropFilter(
                  filter: ui.ImageFilter.blur(
                    sigmaX: _blurSigma,
                    sigmaY: _blurSigma,
                    tileMode: ui.TileMode.clamp,
                  ),
                  child: const SizedBox.expand(),
                ),
              ),
            ),
          child,
        ],
      ),
    );
  }
}

/// A light mesh of theme colours painted once behind a song list. It is
/// deliberately low-contrast so empty and loading states stay readable.
class _SongListAmbientWash extends StatelessWidget {
  const _SongListAmbientWash({required this.scheme, required this.isDark});

  final ColorScheme scheme;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final primary = scheme.primary.withValues(alpha: isDark ? 0.30 : 0.18);
    final tertiary = scheme.tertiary.withValues(alpha: isDark ? 0.18 : 0.14);
    final secondary = scheme.secondary.withValues(alpha: isDark ? 0.12 : 0.10);
    return DecoratedBox(
      decoration: BoxDecoration(color: scheme.surface),
      child: Stack(
        fit: StackFit.expand,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(-0.9, -0.95),
                radius: 1.15,
                colors: [primary, primary.withValues(alpha: 0)],
              ),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(0.95, -0.1),
                radius: 1.05,
                colors: [tertiary, tertiary.withValues(alpha: 0)],
              ),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(-0.5, 0.95),
                radius: 1.05,
                colors: [secondary, secondary.withValues(alpha: 0)],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Platform tint for the cover placeholder, so a missing cover still tells the
/// user which service the song came from.
Color _accentOf(BuildContext context, Song song) =>
    PlatformAccent.neutralColorOf(song.platform);

/// Convenience trailing builder: download button sized for a row.
List<Widget> songRowDownloadTrailing(BuildContext context, Song song) => [
  DownloadButton(song: song, size: 22),
];

/// Kept for pages that need the like toggle inline.
class SongRowLikeButton extends ConsumerWidget {
  final Song song;

  const SongRowLikeButton({super.key, required this.song});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (liked, locked) = ref.watch(
      likesProvider.select(
        (state) => (state.containsSong(song), state.isToggling),
      ),
    );
    return IconButton(
      tooltip: liked ? context.l10n.commonUnlike : context.l10n.commonLike,
      onPressed: locked
          ? null
          : () async {
              final result = await ref
                  .read(likesProvider.notifier)
                  .setLike(song, liked: !liked);
              if (!context.mounted) return;
              if (result.error case final error?) {
                showErrorSnackBar(context, error);
              } else if (result.localOnly) {
                showInfoSnackBar(
                  context,
                  result.change == LikeChange.added
                      ? Tk.localFavoriteAdded
                      : Tk.localFavoriteRemoved,
                );
              }
            },
      icon: Icon(
        liked ? Icons.favorite : Icons.favorite_border,
        size: 20,
        color: liked ? Theme.of(context).colorScheme.error : null,
      ),
      visualDensity: VisualDensity.compact,
    );
  }
}
