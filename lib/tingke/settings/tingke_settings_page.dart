import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tingke/core/source_priority/source_priority.dart';
import 'package:tingke/core/theme/platform_accent.dart';
import 'package:tingke/models/platform_type.dart';

import '../glass/tingke_glass.dart';
import '../l10n/tingke_strings.dart';

/// 设置页：液态玻璃风格骨架 + 播放源 / 搜索源顺序配置。
class TingkeSettingsPage extends ConsumerWidget {
  const TingkeSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final titleColor = dark ? Colors.white : const Color(0xFF10201E);
    final priority = ref.watch(sourcePriorityProvider);
    final notifier = ref.read(sourcePriorityProvider.notifier);

    return Scaffold(
      key: const Key('tingke-settings-page'),
      backgroundColor: Colors.transparent,
      body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 36),
              children: [
                Row(
                  children: [
                    TingkeGlassCircleButton(
                      key: const Key('tingke-settings-back'),
                      icon: Icons.arrow_back_rounded,
                      tooltip: Tk.settingsBack,
                      onPressed: () => Navigator.of(context).maybePop(),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        Tk.settingsTitle,
                        style: textTheme.headlineLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.6,
                          color: titleColor,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                _SourceOrderCard(
                  scope: SourcePriorityScope.playback,
                  keyPrefix: 'playback',
                  title: Tk.settingsPlaybackOrderTitle,
                  hint: Tk.settingsPlaybackOrderHint,
                  order: priority.playbackOrder,
                  onMoveUp: (platform) =>
                      notifier.moveUp(SourcePriorityScope.playback, platform),
                  onMoveDown: (platform) =>
                      notifier.moveDown(SourcePriorityScope.playback, platform),
                ),
                const SizedBox(height: 16),
                _SourceOrderCard(
                  scope: SourcePriorityScope.search,
                  keyPrefix: 'search',
                  title: Tk.settingsSearchOrderTitle,
                  hint: Tk.settingsSearchOrderHint,
                  order: priority.searchOrder,
                  onMoveUp: (platform) =>
                      notifier.moveUp(SourcePriorityScope.search, platform),
                  onMoveDown: (platform) =>
                      notifier.moveDown(SourcePriorityScope.search, platform),
                ),
                const SizedBox(height: 16),
                _SourceOrderCard(
                  scope: SourcePriorityScope.recommendation,
                  keyPrefix: 'recommendation',
                  title: Tk.settingsRecommendationOrderTitle,
                  hint: Tk.settingsRecommendationOrderHint,
                  order: priority.recommendationOrder,
                  onMoveUp: (platform) => notifier.moveUp(
                    SourcePriorityScope.recommendation,
                    platform,
                  ),
                  onMoveDown: (platform) => notifier.moveDown(
                    SourcePriorityScope.recommendation,
                    platform,
                  ),
                ),
                const SizedBox(height: 16),
                Center(
                  child: Text(
                    Tk.settingsMoreComing,
                    style: textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
    );
  }
}

class _SourceOrderCard extends StatelessWidget {
  const _SourceOrderCard({
    required this.scope,
    required this.keyPrefix,
    required this.title,
    required this.hint,
    required this.order,
    required this.onMoveUp,
    required this.onMoveDown,
  });

  final SourcePriorityScope scope;
  final String keyPrefix;
  final String title;
  final String hint;
  final List<PlatformType> order;
  final ValueChanged<PlatformType> onMoveUp;
  final ValueChanged<PlatformType> onMoveDown;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return TingkeGlassPanel(
      radius: 28,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              TingkeGlassIconBadge(
                icon: switch (scope) {
                  SourcePriorityScope.playback =>
                    Icons.play_circle_outline_rounded,
                  SourcePriorityScope.search => Icons.search_rounded,
                  SourcePriorityScope.recommendation =>
                    Icons.auto_awesome_outlined,
                },
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: dark ? Colors.white : const Color(0xFF10201E),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            hint,
            style: textTheme.bodySmall?.copyWith(
              color: cs.onSurfaceVariant,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < order.length; i++) ...[
            if (i > 0) const SizedBox(height: 8),
            _SourceOrderRow(
              keyPrefix: keyPrefix,
              platform: order[i],
              index: i,
              total: order.length,
              onMoveUp: () => onMoveUp(order[i]),
              onMoveDown: () => onMoveDown(order[i]),
            ),
          ],
        ],
      ),
    );
  }
}

class _SourceOrderRow extends StatelessWidget {
  const _SourceOrderRow({
    required this.keyPrefix,
    required this.platform,
    required this.index,
    required this.total,
    required this.onMoveUp,
    required this.onMoveDown,
  });

  final String keyPrefix;
  final PlatformType platform;
  final int index;
  final int total;
  final VoidCallback onMoveUp;
  final VoidCallback onMoveDown;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final accent = PlatformAccent.neutralColorOf(platform);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        color: dark
            ? Colors.white.withValues(alpha: 0.06)
            : Colors.white.withValues(alpha: 0.40),
        border: Border.all(
          color: Colors.white.withValues(alpha: dark ? 0.14 : 0.65),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              color: accent.withValues(alpha: 0.16),
            ),
            child: Icon(
              PlatformAccent.iconOf(platform),
              color: accent,
              size: 19,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  platform.displayName,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (index == 0)
                  Text(
                    Tk.settingsFirstPriority,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: cs.primary,
                    ),
                  ),
              ],
            ),
          ),
          IconButton(
            key: Key('settings-$keyPrefix-up-${platform.name}'),
            tooltip: Tk.settingsMoveUp,
            visualDensity: VisualDensity.compact,
            onPressed: index > 0 ? onMoveUp : null,
            icon: const Icon(Icons.arrow_upward_rounded, size: 20),
          ),
          IconButton(
            key: Key('settings-$keyPrefix-down-${platform.name}'),
            tooltip: Tk.settingsMoveDown,
            visualDensity: VisualDensity.compact,
            onPressed: index < total - 1 ? onMoveDown : null,
            icon: const Icon(Icons.arrow_downward_rounded, size: 20),
          ),
        ],
      ),
    );
  }
}
