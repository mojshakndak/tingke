import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tingke/core/database/app_database.dart';
import 'package:tingke/features/stats/domain/listening_heatmap.dart';
import 'package:tingke/features/stats/presentation/pages/listening_report_page.dart';
import 'package:tingke/features/stats/presentation/providers/listening_stats_provider.dart';
import 'package:tingke/models/artist.dart';
import 'package:tingke/models/platform_type.dart';
import 'package:tingke/models/song.dart';
import 'package:tingke/tingke/l10n/tingke_strings.dart';

class _FakeStats extends ListeningStatsNotifier {
  _FakeStats(ListeningStatsState initial)
    : super(MemoryListeningStatsRepository(), importLegacySnapshot: false) {
    state = initial;
  }

  @override
  Future<void> load() async {}
}

Song _song(String id, String name) => Song(
  id: id,
  platform: PlatformType.netease,
  name: name,
  artists: const [Artist(id: 'a1', name: '歌手甲')],
);

Future<void> _pumpReport(
  WidgetTester tester, {
  required ListeningStatsReport report,
  required ListeningStatsState stats,
}) async {
  tester.view.physicalSize = const Size(420, 1400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        listeningStatsReportProvider.overrideWith((ref) async => report),
        listeningStatsProvider.overrideWith((ref) => _FakeStats(stats)),
      ],
      child: const MaterialApp(home: ListeningReportPage()),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('听歌日历', () {
    test('档位按听歌分钟数固定分档', () {
      expect(listeningHeatmapLevelFor(Duration.zero), 0);
      expect(
        listeningHeatmapLevelFor(Duration.zero, playCount: 1),
        1,
        reason: '有播放但时长为 0 也算听过',
      );
      expect(listeningHeatmapLevelFor(const Duration(minutes: 5)), 1);
      expect(listeningHeatmapLevelFor(const Duration(minutes: 10)), 2);
      expect(listeningHeatmapLevelFor(const Duration(minutes: 29)), 2);
      expect(listeningHeatmapLevelFor(const Duration(minutes: 30)), 3);
      expect(listeningHeatmapLevelFor(const Duration(minutes: 59)), 3);
      expect(listeningHeatmapLevelFor(const Duration(minutes: 60)), 4);
      expect(listeningHeatmapLevelFor(const Duration(hours: 3)), 4);
    });

    test('月网格从周一起排，月初月末补位为 null', () {
      // 2026-06-01 是周一：第一格就是 1 号；7 月 1 日是周三：前面补 2 格。
      final june = ListeningMonthGrid.build(
        days: const [],
        month: DateTime(2026, 6),
      );
      expect(june.year, 2026);
      expect(june.month, 6);
      expect(june.cells.first?.date, DateTime(2026, 6, 1));
      expect(june.cells.length, june.weeks * 7);
      expect(
        june.cells.whereType<ListeningHeatmapCell>().last.date,
        DateTime(2026, 6, 30),
      );

      final july = ListeningMonthGrid.build(
        days: const [],
        month: DateTime(2026, 7),
      );
      expect(july.cellAt(0, 0), isNull);
      expect(july.cellAt(0, 1), isNull);
      expect(july.cellAt(0, 2)?.date, DateTime(2026, 7, 1));
      expect(july.cellAt(999, 0), isNull);
      expect(july.cellAt(0, 9), isNull);
      expect(
        july.cells.whereType<ListeningHeatmapCell>().last.date,
        DateTime(2026, 7, 31),
      );
    });

    test('当天的记录落进对应格子，并汇总本月', () {
      final grid = ListeningMonthGrid.build(
        days: [
          ListeningStatsDay(
            day: listeningDayKey(DateTime(2026, 7, 3)),
            playCount: 4,
            listenDuration: const Duration(minutes: 45),
          ),
          ListeningStatsDay(
            day: listeningDayKey(DateTime(2026, 7, 20)),
            playCount: 1,
            listenDuration: const Duration(minutes: 5),
          ),
          // 别的月份的数据不能混进 7 月
          ListeningStatsDay(
            day: listeningDayKey(DateTime(2026, 8, 1)),
            playCount: 1,
            listenDuration: const Duration(minutes: 90),
          ),
        ],
        month: DateTime(2026, 7),
      );

      final cells = grid.cells.whereType<ListeningHeatmapCell>().toList();
      final july3 = cells.firstWhere((c) => c.date.day == 3);
      expect(july3.level, 3);
      expect(july3.playCount, 4);
      expect(july3.listenDuration, const Duration(minutes: 45));

      final july20 = cells.firstWhere((c) => c.date.day == 20);
      expect(july20.level, 1);

      expect(cells.firstWhere((c) => c.date.day == 4).level, 0);
      expect(grid.activeDayCount, 2);
      expect(grid.totalPlayCount, 5);
      expect(grid.totalDuration, const Duration(minutes: 50));
      expect(grid.lastActiveCell?.date, DateTime(2026, 7, 20));
    });

    test('当前连续从今天往回数，今天还没听就从昨天起算', () {
      final today = DateTime(2026, 7, 1);
      ListeningStatsDay active(int daysAgo) => ListeningStatsDay(
        day: listeningDayKey(
          DateTime(today.year, today.month, today.day - daysAgo),
        ),
        playCount: 1,
        listenDuration: const Duration(minutes: 5),
      );

      final includesToday = [active(0), active(1), active(2), active(5)];
      expect(listeningCurrentStreak(includesToday, today), 3);
      expect(listeningLongestStreak(includesToday), 3);

      final startsYesterday = [active(1), active(2), active(3)];
      expect(listeningCurrentStreak(startsYesterday, today), 3);
      expect(listeningLongestStreak(startsYesterday), 3);

      final broken = [active(2), active(3), active(4)];
      expect(listeningCurrentStreak(broken, today), 0, reason: '昨天和今天都没听，连续已断');
      expect(listeningLongestStreak(broken), 3);

      final longestInMiddle = [
        active(0),
        active(10),
        active(11),
        active(12),
        active(13),
      ];
      expect(listeningCurrentStreak(longestInMiddle, today), 1);
      expect(listeningLongestStreak(longestInMiddle), 4);

      expect(listeningCurrentStreak(const [], today), 0);
      expect(listeningLongestStreak(const []), 0);
    });
  });

  group('报告数据', () {
    test('loadReport 取满 371 天的按日序列，而不是旧默认的 30 天', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final repository = DriftListeningStatsRepository(db);
      final anchor = DateTime(2026, 5, 30, 12);
      for (var i = 0; i < 40; i++) {
        final song = _song('day-$i', '歌 $i');
        final at = anchor.subtract(Duration(days: i));
        await repository.recordSongStarted(song, at: at);
        await repository.addListenedDuration(
          song,
          const Duration(minutes: 1),
          at: at,
        );
      }

      final report = await repository.loadReport();

      expect(report.days, hasLength(40));
    });
  });

  group('听歌报告页', () {
    testWidgets('有数据时渲染总览、月热力图、时段、歌手榜与榜单歌曲', (tester) async {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      String dayKey(int daysAgo) => listeningDayKey(
        DateTime(today.year, today.month, today.day - daysAgo),
      );
      final report = ListeningStatsReport(
        artists: const [
          ListeningStatsDimension(
            label: '歌手甲',
            playCount: 5,
            listenDuration: Duration(minutes: 40),
          ),
        ],
        albums: const [
          ListeningStatsDimension(
            label: '专辑一',
            playCount: 5,
            listenDuration: Duration(minutes: 40),
          ),
        ],
        platforms: const [
          ListeningStatsDimension(
            label: 'netease',
            playCount: 5,
            listenDuration: Duration(minutes: 40),
          ),
        ],
        days: [
          ListeningStatsDay(
            day: dayKey(0),
            playCount: 5,
            listenDuration: const Duration(minutes: 45),
          ),
          ListeningStatsDay(
            day: dayKey(1),
            playCount: 3,
            listenDuration: const Duration(minutes: 20),
          ),
        ],
        hours: [
          for (var hour = 0; hour < 24; hour++)
            ListeningStatsHourBucket(
              hour: hour,
              playCount: hour == 22 ? 5 : 0,
              listenDuration: hour == 22
                  ? const Duration(minutes: 45)
                  : Duration.zero,
            ),
        ],
      );
      final entry = ListeningStatsSongEntry(
        songId: 's1',
        platform: PlatformType.netease,
        songName: '夜曲',
        artistNames: '歌手甲',
        playCount: 5,
        listenDuration: const Duration(minutes: 45),
        lastListenedAt: today,
      );
      final stats = ListeningStatsState(
        totalPlayCount: 9,
        totalListenDuration: const Duration(minutes: 70),
        totalSongCount: 1,
        activeDayCount: 2,
        topSongs: [entry],
        allSongs: [entry],
      );

      await _pumpReport(tester, report: report, stats: stats);

      expect(find.text(Tk.reportTitle), findsOneWidget);
      expect(find.text(Tk.reportTotalDuration), findsOneWidget);
      expect(find.text(Tk.reportHeatmapTitle), findsOneWidget);
      expect(
        find.text(Tk.reportMonthTitle(now.year, now.month)),
        findsOneWidget,
      );
      expect(find.text(Tk.reportStreak(2, 2)), findsOneWidget);
      expect(find.text(Tk.reportHoursPeak(22)), findsOneWidget);
      expect(find.text(Tk.reportTopArtists), findsOneWidget);
      expect(find.text(Tk.reportTopAlbums), findsOneWidget);
      expect(find.text(Tk.reportPlatforms), findsOneWidget);
      expect(find.text(Tk.reportTopSongs), findsOneWidget);
      expect(find.text('歌手甲'), findsWidgets);
      expect(find.text('网易云音乐'), findsOneWidget);
      expect(find.text('夜曲'), findsOneWidget);
      expect(find.text(Tk.retry), findsNothing);
      // 当月有数据 → 默认选中最后一天有记录的日子并显示明细。
      expect(find.textContaining(Tk.reportDateLabel(today)), findsWidgets);
    });

    testWidgets('可以翻到上个月再翻回来，翻月后显示那个月的明细', (tester) async {
      final now = DateTime.now();
      final thisMonth = DateTime(now.year, now.month);
      final prevMonth = DateTime(now.year, now.month - 1);
      final prevDay = DateTime(prevMonth.year, prevMonth.month, 15);

      final report = ListeningStatsReport(
        days: [
          ListeningStatsDay(
            day: listeningDayKey(prevDay),
            playCount: 2,
            listenDuration: const Duration(minutes: 10),
          ),
        ],
      );

      await _pumpReport(
        tester,
        report: report,
        stats: const ListeningStatsState(),
      );

      expect(
        find.text(Tk.reportMonthTitle(thisMonth.year, thisMonth.month)),
        findsOneWidget,
      );
      expect(find.text(Tk.reportMonthEmpty), findsOneWidget);

      await tester.tap(find.byKey(const Key('report-prev-month')));
      await tester.pumpAndSettle();

      expect(
        find.text(Tk.reportMonthTitle(prevMonth.year, prevMonth.month)),
        findsOneWidget,
      );
      expect(
        find.text(
          Tk.reportDayDetail(
            Tk.reportDateLabel(prevDay),
            Tk.reportDurationText(const Duration(minutes: 10)),
            2,
          ),
        ),
        findsOneWidget,
      );

      // 再往前翻：没有更早的数据，上个月按钮禁用。
      final prevButton = tester.widget<IconButton>(
        find.byKey(const Key('report-prev-month')),
      );
      expect(prevButton.onPressed, isNull);

      await tester.tap(find.byKey(const Key('report-next-month')));
      await tester.pumpAndSettle();
      expect(
        find.text(Tk.reportMonthTitle(thisMonth.year, thisMonth.month)),
        findsOneWidget,
      );

      // 已经在本月：下个月按钮禁用。
      final nextButton = tester.widget<IconButton>(
        find.byKey(const Key('report-next-month')),
      );
      expect(nextButton.onPressed, isNull);
    });

    testWidgets('空报告不崩溃，显示占位文案', (tester) async {
      await _pumpReport(
        tester,
        report: const ListeningStatsReport(),
        stats: const ListeningStatsState(),
      );

      expect(find.text(Tk.reportTitle), findsOneWidget);
      expect(find.text(Tk.reportHeatmapTitle), findsOneWidget);
      expect(find.text(Tk.reportMonthEmpty), findsOneWidget);
      expect(find.text(Tk.reportNoData), findsWidgets);
    });
  });
}
