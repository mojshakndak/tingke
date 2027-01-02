import 'package:flutter/foundation.dart';

import 'listening_stats.dart';

/// 热力图档位：0 = 没听，1..4 由浅到深。
const int listeningHeatmapMaxLevel = 4;

/// 报告按日序列默认取多少天（53 周 ≈ 一年，够逐月翻回最早的数据月）。
const int listeningReportDayWindow = 53 * 7;

/// 一天听歌时长 → 热力图档位。
///
/// 固定阈值而不是按区间最大值分位：格子是跨周对比的，某天听 6 小时会把
/// 其他所有天都压成最浅一档。
int listeningHeatmapLevelFor(Duration listenDuration, {int playCount = 0}) {
  if (listenDuration <= Duration.zero) return playCount > 0 ? 1 : 0;
  final minutes = listenDuration.inMinutes;
  if (minutes < 10) return 1;
  if (minutes < 30) return 2;
  if (minutes < 60) return 3;
  return 4;
}

/// `'YYYY-MM-DD'`（本地时区），与 `DailyStats.day` 的键一致。
String listeningDayKey(DateTime date) {
  final local = date.toLocal();
  final month = local.month.toString().padLeft(2, '0');
  final day = local.day.toString().padLeft(2, '0');
  return '${local.year}-$month-$day';
}

/// 一个格子的数据。
@immutable
class ListeningHeatmapCell {
  const ListeningHeatmapCell({
    required this.date,
    required this.listenDuration,
    required this.playCount,
    required this.level,
  });

  /// 本地日期（只有年月日有意义）。
  final DateTime date;
  final Duration listenDuration;
  final int playCount;

  /// 0..4，见 [listeningHeatmapLevelFor]。
  final int level;

  bool get isActive => level > 0;
}

/// 一个月的听歌日历网格（周一为第一列，7 列 × 4~6 行）。
///
/// `cells` 按行展开，长度是 `weeks * 7`；月初/月末的补位是 null（不画格子）。
@immutable
class ListeningMonthGrid {
  const ListeningMonthGrid({
    required this.year,
    required this.month,
    required this.weeks,
    required this.cells,
  });

  final int year;
  final int month;
  final int weeks;

  /// 行优先：下标 = 行 * 7 + 列（0 = 周一 … 6 = 周日）。
  final List<ListeningHeatmapCell?> cells;

  factory ListeningMonthGrid.build({
    required List<ListeningStatsDay> days,
    required DateTime month,
  }) {
    final year = month.year;
    final monthNumber = month.month;
    final firstDay = DateTime(year, monthNumber, 1);
    final daysInMonth = DateTime(year, monthNumber + 1, 0).day;
    // 周一 = 0 … 周日 = 6
    final leading = firstDay.weekday - 1;
    final totalSlots = ((leading + daysInMonth + 6) ~/ 7) * 7;
    final byDay = <String, ListeningStatsDay>{
      for (final day in days) day.day: day,
    };
    final cells = <ListeningHeatmapCell?>[];
    for (var index = 0; index < totalSlots; index++) {
      final dayNumber = index - leading + 1;
      if (dayNumber < 1 || dayNumber > daysInMonth) {
        cells.add(null);
        continue;
      }
      final date = DateTime(year, monthNumber, dayNumber);
      final entry = byDay[listeningDayKey(date)];
      final duration = entry?.listenDuration ?? Duration.zero;
      final plays = entry?.playCount ?? 0;
      cells.add(
        ListeningHeatmapCell(
          date: date,
          listenDuration: duration,
          playCount: plays,
          level: listeningHeatmapLevelFor(duration, playCount: plays),
        ),
      );
    }
    return ListeningMonthGrid(
      year: year,
      month: monthNumber,
      weeks: totalSlots ~/ 7,
      cells: cells,
    );
  }

  /// 行（0 = 第一周）/ 列（0 = 周一）对应的格子；补位和越界返回 null。
  ListeningHeatmapCell? cellAt(int row, int column) {
    if (row < 0 || row >= weeks || column < 0 || column > 6) return null;
    return cells[row * 7 + column];
  }

  /// 这个月有听歌记录的天数。
  int get activeDayCount {
    var count = 0;
    for (final cell in cells) {
      if (cell != null && cell.isActive) count++;
    }
    return count;
  }

  Duration get totalDuration {
    var total = Duration.zero;
    for (final cell in cells) {
      if (cell != null) total += cell.listenDuration;
    }
    return total;
  }

  int get totalPlayCount {
    var total = 0;
    for (final cell in cells) {
      if (cell != null) total += cell.playCount;
    }
    return total;
  }

  /// 这个月最后一个有记录的日子（没有就返回 null）。
  ListeningHeatmapCell? get lastActiveCell {
    ListeningHeatmapCell? last;
    for (final cell in cells) {
      if (cell != null && cell.isActive) last = cell;
    }
    return last;
  }
}

/// 当前连续听歌天数：今天还没听就从昨天起算（一天没过完不该断签）。
int listeningCurrentStreak(List<ListeningStatsDay> days, DateTime today) {
  final active = _activeDayKeys(days);
  var cursor = DateTime(today.year, today.month, today.day);
  if (!active.contains(listeningDayKey(cursor))) {
    cursor = DateTime(cursor.year, cursor.month, cursor.day - 1);
    if (!active.contains(listeningDayKey(cursor))) return 0;
  }
  var count = 0;
  while (active.contains(listeningDayKey(cursor))) {
    count++;
    cursor = DateTime(cursor.year, cursor.month, cursor.day - 1);
  }
  return count;
}

/// 整段按日序列里最长的一段连续天数。
int listeningLongestStreak(List<ListeningStatsDay> days) {
  final dates = <DateTime>[];
  for (final day in days) {
    if (day.listenDuration <= Duration.zero && day.playCount <= 0) continue;
    final parsed = DateTime.tryParse(day.day);
    if (parsed == null) continue;
    dates.add(DateTime(parsed.year, parsed.month, parsed.day));
  }
  dates.sort();
  var best = 0;
  var run = 0;
  DateTime? previous;
  for (final date in dates) {
    final contiguous =
        previous != null &&
        DateTime(previous.year, previous.month, previous.day + 1) == date;
    run = contiguous ? run + 1 : 1;
    previous = date;
    if (run > best) best = run;
  }
  return best;
}

Set<String> _activeDayKeys(List<ListeningStatsDay> days) => <String>{
  for (final day in days)
    if (day.listenDuration > Duration.zero || day.playCount > 0) day.day,
};
