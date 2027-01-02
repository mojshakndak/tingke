import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/platform_accent.dart';
import '../../../../core/widgets/song_row.dart';
import '../../../../models/artist.dart';
import '../../../../models/platform_type.dart';
import '../../../../models/song.dart';
import '../../../../tingke/glass/tingke_glass.dart';
import '../../../../tingke/l10n/tingke_strings.dart';
import '../../../player/presentation/providers/player_provider.dart';
import '../../domain/listening_heatmap.dart';
import '../providers/listening_stats_provider.dart';

/// 听歌报告页：总览 + 热力图 + 时段分布 + 歌手/专辑/平台/歌曲榜。
///
/// 数据全部来自 `listeningStatsReportProvider`（DailyStats + PlayEvents 的
/// SQL 聚合）和 `listeningStatsProvider`（总览与歌曲榜），本页只负责展示。
class ListeningReportPage extends ConsumerWidget {
  const ListeningReportPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final titleColor = dark ? Colors.white : const Color(0xFF10201E);
    final stats = ref.watch(listeningStatsProvider);
    final reportAsync = ref.watch(listeningStatsReportProvider);

    return Scaffold(
      key: const Key('listening-report-page'),
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(listeningStatsReportProvider);
            await ref.read(listeningStatsProvider.notifier).load();
            await ref.read(listeningStatsReportProvider.future);
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 36),
            children: [
              Row(
                children: [
                  TingkeGlassCircleButton(
                    key: const Key('listening-report-back'),
                    icon: Icons.arrow_back_rounded,
                    tooltip: Tk.reportBack,
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      Tk.reportTitle,
                      style: textTheme.headlineLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.6,
                        color: titleColor,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _OverviewCard(stats: stats),
              const SizedBox(height: 14),
              reportAsync.when(
                loading: () => const _ReportLoadingCard(),
                error: (error, stackTrace) => _ReportErrorCard(
                  onRetry: () => ref.invalidate(listeningStatsReportProvider),
                ),
                data: (report) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _MonthHeatmapCard(days: report.days),
                    const SizedBox(height: 14),
                    _HoursCard(hours: report.hours),
                    const SizedBox(height: 14),
                    _RankedDimensionCard(
                      title: Tk.reportTopArtists,
                      icon: Icons.mic_external_on_rounded,
                      entries: report.artists,
                    ),
                    const SizedBox(height: 14),
                    _RankedDimensionCard(
                      title: Tk.reportTopAlbums,
                      icon: Icons.album_rounded,
                      entries: report.albums,
                    ),
                    const SizedBox(height: 14),
                    _PlatformCard(platforms: report.platforms),
                    const SizedBox(height: 14),
                    _TopSongsCard(entries: stats.topSongs),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 顶部四个数字：累计时长 / 播放次数 / 听过的歌 / 活跃天数。
class _OverviewCard extends StatelessWidget {
  const _OverviewCard({required this.stats});

  final ListeningStatsState stats;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final items = <({String value, String label})>[
      (
        value: Tk.reportDurationText(stats.totalListenDuration),
        label: Tk.reportTotalDuration,
      ),
      (value: '${stats.totalPlayCount}', label: Tk.reportTotalPlays),
      (value: '${stats.totalSongCount}', label: Tk.reportSongCount),
      (value: '${stats.activeDayCount}', label: Tk.reportActiveDays),
    ];
    return TingkeGlassPanel(
      padding: const EdgeInsets.fromLTRB(10, 18, 10, 18),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final item in items)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Column(
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        item.value,
                        maxLines: 1,
                        style: textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      item.label,
                      textAlign: TextAlign.center,
                      style: textTheme.labelSmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 按月展示的听歌热力图：7 列日历（周一开头）+ 上月/下月切换 + 点击看当天。
class _MonthHeatmapCard extends StatefulWidget {
  const _MonthHeatmapCard({required this.days});

  final List<ListeningStatsDay> days;

  @override
  State<_MonthHeatmapCard> createState() => _MonthHeatmapCardState();
}

class _MonthHeatmapCardState extends State<_MonthHeatmapCard> {
  late DateTime _month;
  DateTime? _selectedDate;

  @override
  void initState() {
    super.initState();
    _month = _monthOf(DateTime.now());
    _selectDefault();
  }

  @override
  void didUpdateWidget(covariant _MonthHeatmapCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.days, widget.days)) {
      // 数据刷新后保持正在看的月份，只重新挑默认选中的日子。
      if (!_canGoNext) _month = _monthOf(DateTime.now());
      _selectDefault();
    }
  }

  static DateTime _monthOf(DateTime time) => DateTime(time.year, time.month);

  ListeningMonthGrid get _grid =>
      ListeningMonthGrid.build(days: widget.days, month: _month);

  void _selectDefault() {
    _selectedDate = _grid.lastActiveCell?.date;
  }

  /// 最早能翻到哪个月：有数据的最早月份；一条数据都没有时只能看本月。
  DateTime? _earliestMonth() {
    DateTime? earliest;
    for (final day in widget.days) {
      final parsed = DateTime.tryParse(day.day);
      if (parsed == null) continue;
      final month = _monthOf(parsed);
      if (earliest == null || month.isBefore(earliest)) earliest = month;
    }
    return earliest;
  }

  bool get _canGoPrev {
    final earliest = _earliestMonth();
    if (earliest == null) return false;
    return _month.isAfter(earliest);
  }

  bool get _canGoNext => _month.isBefore(_monthOf(DateTime.now()));

  void _shiftMonth(int delta) {
    setState(() {
      _month = DateTime(_month.year, _month.month + delta);
      _selectDefault();
    });
  }

  List<Color> _levelColors(ColorScheme cs, bool dark) => <Color>[
    cs.onSurface.withValues(alpha: dark ? 0.09 : 0.07),
    cs.primary.withValues(alpha: 0.26),
    cs.primary.withValues(alpha: 0.46),
    cs.primary.withValues(alpha: 0.70),
    cs.primary,
  ];

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final grid = _grid;
    final colors = _levelColors(cs, dark);
    final today = DateTime.now();

    ListeningHeatmapCell? selected;
    for (final cell in grid.cells) {
      if (cell != null && cell.date == _selectedDate) {
        selected = cell;
        break;
      }
    }

    final detail = selected != null
        ? (selected.isActive
              ? Tk.reportDayDetail(
                  Tk.reportDateLabel(selected.date),
                  Tk.reportDurationText(selected.listenDuration),
                  selected.playCount,
                )
              : Tk.reportDayEmpty(Tk.reportDateLabel(selected.date)))
        : (grid.activeDayCount > 0
              ? Tk.reportMonthSummary(
                  Tk.reportDurationText(grid.totalDuration),
                  grid.totalPlayCount,
                  grid.activeDayCount,
                )
              : Tk.reportMonthEmpty);

    return TingkeGlassPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  Tk.reportHeatmapTitle,
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                Tk.reportStreak(
                  listeningCurrentStreak(widget.days, today),
                  listeningLongestStreak(widget.days),
                ),
                style: textTheme.labelSmall?.copyWith(
                  color: cs.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              IconButton(
                key: const Key('report-prev-month'),
                onPressed: _canGoPrev ? () => _shiftMonth(-1) : null,
                tooltip: Tk.reportPrevMonth,
                icon: const Icon(Icons.chevron_left_rounded),
                visualDensity: VisualDensity.compact,
              ),
              Expanded(
                child: Text(
                  Tk.reportMonthTitle(_month.year, _month.month),
                  textAlign: TextAlign.center,
                  style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              IconButton(
                key: const Key('report-next-month'),
                onPressed: _canGoNext ? () => _shiftMonth(1) : null,
                tooltip: Tk.reportNextMonth,
                icon: const Icon(Icons.chevron_right_rounded),
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
          Row(
            children: [
              for (final label in Tk.reportWeekdayHeader)
                Expanded(
                  child: Center(
                    child: Text(
                      label,
                      style: textTheme.labelSmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          GridView.count(
            crossAxisCount: 7,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 6,
            crossAxisSpacing: 6,
            childAspectRatio: 1,
            children: [
              for (final cell in grid.cells)
                _HeatmapDayCell(
                  cell: cell,
                  colors: colors,
                  selected: cell != null && cell.date == _selectedDate,
                  onTap: cell == null
                      ? null
                      : () => setState(() => _selectedDate = cell.date),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  detail,
                  style: textTheme.labelMedium?.copyWith(
                    color: selected?.isActive == true
                        ? cs.onSurface
                        : cs.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                Tk.reportLegendLess,
                style: textTheme.labelSmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: 4),
              for (var level = 0; level <= listeningHeatmapMaxLevel; level++)
                Padding(
                  padding: const EdgeInsets.only(left: 3),
                  child: Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: colors[level],
                      borderRadius: BorderRadius.circular(2.5),
                    ),
                  ),
                ),
              const SizedBox(width: 4),
              Text(
                Tk.reportLegendMore,
                style: textTheme.labelSmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 月历里的一天：只按热力档位上色（0 = 最淡），选中时描边。
class _HeatmapDayCell extends StatelessWidget {
  const _HeatmapDayCell({
    required this.cell,
    required this.colors,
    required this.selected,
    required this.onTap,
  });

  final ListeningHeatmapCell? cell;
  final List<Color> colors;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final day = cell;
    if (day == null) return const SizedBox.shrink();
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          color: colors[day.level],
          borderRadius: BorderRadius.circular(10),
          border: selected
              ? Border.all(color: cs.onSurface, width: 1.6)
              : null,
        ),
      ),
    );
  }
}

/// 24 小时听歌分布柱状图 + 峰值提示。
class _HoursCard extends StatelessWidget {
  const _HoursCard({required this.hours});

  final List<ListeningStatsHourBucket> hours;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    var maxMs = 0;
    var peakHour = 0;
    for (final bucket in hours) {
      final ms = bucket.listenDuration.inMilliseconds;
      if (ms > maxMs) {
        maxMs = ms;
        peakHour = bucket.hour;
      }
    }
    final hasData = maxMs > 0;

    return TingkeGlassPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  Tk.reportHoursTitle,
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (hasData)
                Text(
                  Tk.reportHoursPeak(peakHour),
                  style: textTheme.labelSmall?.copyWith(
                    color: cs.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 96,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final bucket in hours)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 1),
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: Container(
                          height: hasData
                              ? 4 +
                                    90 *
                                        (bucket.listenDuration.inMilliseconds /
                                            maxMs)
                              : 4,
                          decoration: BoxDecoration(
                            color: bucket.hour == peakHour && hasData
                                ? cs.primary
                                : cs.primary.withValues(alpha: 0.32),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              for (var hour = 0; hour < hours.length; hour++)
                Expanded(
                  child:
                      hour == 0 ||
                          hour == 6 ||
                          hour == 12 ||
                          hour == 18 ||
                          hour == 23
                      ? Text(
                          '$hour',
                          textAlign: TextAlign.center,
                          style: textTheme.labelSmall?.copyWith(
                            color: cs.onSurfaceVariant,
                            fontSize: 10,
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 歌手榜 / 专辑榜：第几名、名字、时长、占比条。
class _RankedDimensionCard extends StatelessWidget {
  const _RankedDimensionCard({
    required this.title,
    required this.icon,
    required this.entries,
  });

  final String title;
  final IconData icon;
  final List<ListeningStatsDimension> entries;

  static const int maxRows = 10;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final top = entries.take(maxRows).toList(growable: false);
    final maxMs = top.isEmpty ? 0 : top.first.listenDuration.inMilliseconds;

    return TingkeGlassPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: cs.primary),
              const SizedBox(width: 8),
              Text(
                title,
                style: textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (top.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                Tk.reportNoData,
                style: textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            )
          else
            for (var i = 0; i < top.length; i++)
              _DimensionRow(
                index: i + 1,
                entry: top[i],
                fraction: maxMs > 0
                    ? top[i].listenDuration.inMilliseconds / maxMs
                    : 0,
              ),
        ],
      ),
    );
  }
}

class _DimensionRow extends StatelessWidget {
  const _DimensionRow({
    required this.index,
    required this.entry,
    required this.fraction,
  });

  final int index;
  final ListeningStatsDimension entry;
  final double fraction;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          SizedBox(
            width: 22,
            child: Text(
              '$index',
              style: textTheme.labelMedium?.copyWith(
                color: index <= 3 ? cs.primary : cs.onSurfaceVariant,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: fraction.clamp(0.0, 1.0),
                    minHeight: 4,
                    backgroundColor: cs.outlineVariant.withValues(alpha: 0.35),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(
            Tk.reportDurationText(entry.listenDuration),
            style: textTheme.labelSmall?.copyWith(color: cs.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

/// 平台占比：网易云 / QQ 音乐 / 酷狗的时长份额。
class _PlatformCard extends StatelessWidget {
  const _PlatformCard({required this.platforms});

  final List<ListeningStatsDimension> platforms;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    var totalMs = 0;
    for (final entry in platforms) {
      totalMs += entry.listenDuration.inMilliseconds;
    }

    return TingkeGlassPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.hub_rounded, size: 18, color: cs.primary),
              const SizedBox(width: 8),
              Text(
                Tk.reportPlatforms,
                style: textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (platforms.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                Tk.reportNoData,
                style: textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            )
          else
            for (final entry in platforms)
              _platformRow(context, entry, totalMs),
        ],
      ),
    );
  }

  Widget _platformRow(
    BuildContext context,
    ListeningStatsDimension entry,
    int totalMs,
  ) {
    final cs = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final type = PlatformType.tryParse(entry.label);
    final color = type != null
        ? PlatformAccent.neutralColorOf(type)
        : cs.primary;
    final fraction = totalMs > 0
        ? entry.listenDuration.inMilliseconds / totalMs
        : 0.0;
    final percent = (fraction * 100).round();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  type?.displayName ?? entry.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text(
                '$percent% · ${Tk.reportDurationText(entry.listenDuration)}',
                style: textTheme.labelSmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: fraction.clamp(0.0, 1.0),
              minHeight: 4,
              color: color,
              backgroundColor: cs.outlineVariant.withValues(alpha: 0.35),
            ),
          ),
        ],
      ),
    );
  }
}

/// 常听歌曲 Top 20（数据来自 listeningStatsProvider.topSongs）。
class _TopSongsCard extends ConsumerWidget {
  const _TopSongsCard({required this.entries});

  final List<ListeningStatsSongEntry> entries;

  static const int maxRows = 20;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final top = entries.take(maxRows).toList(growable: false);
    final songs = <Song>[
      for (final entry in top)
        Song(
          id: entry.songId,
          platform: entry.platform,
          name: entry.songName.isEmpty ? Tk.unknownSong : entry.songName,
          artists: [
            Artist(
              id: '',
              name: entry.artistNames.isEmpty
                  ? Tk.unknownArtist
                  : entry.artistNames,
            ),
          ],
          coverUrl: entry.coverUrl,
        ),
    ];

    return TingkeGlassPanel(
      padding: const EdgeInsets.fromLTRB(0, 16, 0, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Icon(Icons.music_note_rounded, size: 18, color: cs.primary),
                const SizedBox(width: 8),
                Text(
                  Tk.reportTopSongs,
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          if (top.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text(
                Tk.reportNoData,
                style: textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            )
          else
            for (var i = 0; i < top.length; i++)
              SongRow(
                key: ValueKey('report-song-${top[i].key}'),
                song: songs[i],
                index: i + 1,
                coverSize: 40,
                onTap: () => unawaited(
                  ref
                      .read(playerProvider.notifier)
                      .playPlaylist(songs, startIndex: i),
                ),
                trailing: [
                  Padding(
                    padding: const EdgeInsets.only(left: 8, right: 12),
                    child: Text(
                      Tk.reportDurationText(top[i].listenDuration),
                      style: textTheme.labelSmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
        ],
      ),
    );
  }
}

class _ReportLoadingCard extends StatelessWidget {
  const _ReportLoadingCard();

  @override
  Widget build(BuildContext context) {
    return const TingkeGlassPanel(
      child: SizedBox(
        height: 160,
        child: Center(child: CircularProgressIndicator()),
      ),
    );
  }
}

class _ReportErrorCard extends StatelessWidget {
  const _ReportErrorCard({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return TingkeGlassPanel(
      child: Column(
        children: [
          const SizedBox(height: 8),
          Icon(Icons.error_outline_rounded, color: cs.error),
          const SizedBox(height: 8),
          Text(Tk.reportLoadFailed, style: textTheme.bodyMedium),
          const SizedBox(height: 8),
          TextButton(onPressed: onRetry, child: const Text(Tk.retry)),
        ],
      ),
    );
  }
}
