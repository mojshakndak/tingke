import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tingke/tingke/l10n/tingke_strings.dart';
import 'package:tingke/tingke/timer/focus_history_calendar.dart';
import 'package:tingke/tingke/timer/focus_history_calendar_widget.dart';
import 'package:tingke/tingke/timer/focus_timer.dart';

FocusSession _session(
  DateTime startedAt,
  int seconds, {
  bool completed = false,
}) => FocusSession(
  id: startedAt.toIso8601String(),
  mode: completed ? FocusTimerMode.pomodoro : FocusTimerMode.stopwatch,
  startedAt: startedAt,
  endedAt: startedAt.add(Duration(seconds: seconds)),
  durationSeconds: seconds,
  completed: completed,
);

/// Fixed local-time fixture around the 2026/2027 boundary.
///
/// - current day (Wed 2026-12-30): 1500 + 600 = 2100s (35 min)
/// - current week (Mon 12-28 .. Sun 2027-01-03): 600 + 900 + 2100 + 300
///   = 3900s (1h 05m)
/// - current month (Dec 2026): 1800 + 600 + 900 + 2100 = 5400s (1h 30m)
/// - Sunday 12-27 belongs to the previous week but the same month
/// - Saturday 2027-01-02 belongs to the current week but the next month
FocusHistory _seededHistory() => FocusHistory(
  sessions: [
    _session(DateTime(2026, 12, 27, 10), 1800, completed: true),
    _session(DateTime(2026, 12, 28, 9), 600, completed: true),
    _session(DateTime(2026, 12, 29, 9), 900),
    _session(DateTime(2026, 12, 30, 9), 1500, completed: true),
    _session(DateTime(2026, 12, 30, 11), 600),
    _session(DateTime(2027, 1, 2, 9), 300, completed: true),
  ],
);

final _now = DateTime(2026, 12, 30, 14, 30);

Future<void> _pumpCalendar(
  WidgetTester tester, {
  required FocusHistory history,
  DateTime Function()? clock,
}) async {
  await tester.binding.setSurfaceSize(const Size(320, 800));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        focusHistoryCalendarProvider.overrideWith(
          (ref) => FocusHistoryCalendarNotifier(clock: clock ?? () => _now),
        ),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: FocusHistoryCalendarWidget(history: history),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

String _textByKey(WidgetTester tester, String key) {
  return tester.widget<Text>(find.byKey(Key(key))).data!;
}

Future<void> _tapKey(WidgetTester tester, String key) async {
  final finder = find.byKey(Key(key));
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  group('calendar period calculations', () {
    test('day, week and month use local calendar boundaries', () {
      final day = focusHistoryPeriod(
        FocusHistoryViewMode.day,
        DateTime(2026, 12, 30, 23, 59),
      );
      expect(day.start, DateTime(2026, 12, 30));
      expect(day.endExclusive, DateTime(2026, 12, 31));
      expect(day.days, [DateTime(2026, 12, 30)]);

      final week = focusHistoryPeriod(
        FocusHistoryViewMode.week,
        DateTime(2027, 1, 2, 8),
      );
      expect(week.start, DateTime(2026, 12, 28));
      expect(week.start.weekday, DateTime.monday);
      expect(week.endExclusive, DateTime(2027, 1, 4));
      expect(week.days, hasLength(7));
      expect(week.days.first, DateTime(2026, 12, 28));
      expect(week.days.last, DateTime(2027, 1, 3));

      final month = focusHistoryPeriod(
        FocusHistoryViewMode.month,
        DateTime(2026, 12, 30),
      );
      expect(month.start, DateTime(2026, 12, 1));
      expect(month.endExclusive, DateTime(2027, 1, 1));
      expect(month.days, hasLength(31));
      expect(month.days.first, DateTime(2026, 12, 1));
      expect(month.days.last, DateTime(2026, 12, 31));

      final leapFebruary = focusHistoryPeriod(
        FocusHistoryViewMode.month,
        DateTime(2028, 2, 15),
      );
      expect(leapFebruary.days, hasLength(29));
    });

    test('period totals include saved sessions of every kind and cleared data', () {
      final history = _seededHistory();
      final day = focusHistoryPeriod(FocusHistoryViewMode.day, _now);
      final week = focusHistoryPeriod(FocusHistoryViewMode.week, _now);
      final month = focusHistoryPeriod(FocusHistoryViewMode.month, _now);

      expect(focusSecondsInPeriod(history, day), 2100);
      expect(focusSecondsInPeriod(history, week), 3900);
      expect(focusSecondsInPeriod(history, month), 5400);
      expect(history.secondsOn(DateTime(2026, 12, 30)), 2100);
      expect(history.secondsOn(DateTime(2026, 12, 27)), 1800);
      expect(history.secondsOn(DateTime(2027, 1, 2)), 300);

      // Clearing details keeps daily totals, so all period totals must survive.
      final cleared = history.withoutSessions();
      expect(cleared.sessions, isEmpty);
      expect(focusSecondsInPeriod(cleared, day), 2100);
      expect(focusSecondsInPeriod(cleared, week), 3900);
      expect(focusSecondsInPeriod(cleared, month), 5400);
    });

    test('notifier changes view and moves by the selected period unit', () {
      final notifier = FocusHistoryCalendarNotifier(clock: () => _now);
      addTearDown(notifier.dispose);

      expect(notifier.state.viewMode, FocusHistoryViewMode.day);
      expect(notifier.state.today, DateTime(2026, 12, 30));
      expect(notifier.state.selectedDate, DateTime(2026, 12, 30));

      notifier.nextPeriod();
      expect(notifier.state.selectedDate, DateTime(2026, 12, 31));
      notifier.prevPeriod();
      expect(notifier.state.selectedDate, DateTime(2026, 12, 30));

      notifier.setViewMode(FocusHistoryViewMode.week);
      expect(notifier.state.selectedDate, DateTime(2026, 12, 30));
      notifier.prevPeriod();
      expect(notifier.state.selectedDate, DateTime(2026, 12, 23));
      notifier.nextPeriod();
      expect(notifier.state.selectedDate, DateTime(2026, 12, 30));

      notifier.setViewMode(FocusHistoryViewMode.month);
      notifier.selectDate(DateTime(2026, 12, 31, 23, 59));
      expect(notifier.state.selectedDate, DateTime(2026, 12, 31));
      notifier.nextPeriod();
      expect(notifier.state.selectedDate, DateTime(2027, 1, 31));
      notifier.nextPeriod();
      expect(notifier.state.selectedDate, DateTime(2027, 2, 28));

      notifier.jumpToToday();
      expect(notifier.state.selectedDate, DateTime(2026, 12, 30));
      expect(notifier.state.viewMode, FocusHistoryViewMode.month);
    });

    test(
      'midnight refresh follows today unless a historical day is selected',
      () {
        var now = DateTime(2026, 12, 30, 23, 59);
        final notifier = FocusHistoryCalendarNotifier(clock: () => now);
        addTearDown(notifier.dispose);

        notifier.setViewMode(FocusHistoryViewMode.week);
        now = DateTime(2026, 12, 31, 0, 1);
        notifier.refreshToday();
        expect(notifier.state.today, DateTime(2026, 12, 31));
        expect(notifier.state.selectedDate, DateTime(2026, 12, 31));
        expect(notifier.state.viewMode, FocusHistoryViewMode.week);

        notifier.selectDate(DateTime(2026, 12, 20));
        now = DateTime(2027, 1, 1, 0, 1);
        notifier.refreshToday();
        expect(notifier.state.today, DateTime(2027, 1, 1));
        expect(notifier.state.selectedDate, DateTime(2026, 12, 20));
      },
    );
  });

  group('calendar widget', () {
    testWidgets('switches day, week and month statistics with daily detail', (
      tester,
    ) async {
      await _pumpCalendar(tester, history: _seededHistory());

      expect(_textByKey(tester, 'focus-calendar-title'), '2026年12月30日');
      expect(_textByKey(tester, 'focus-calendar-total-value'), '35 分钟');
      expect(_textByKey(tester, 'focus-calendar-total-label'), Tk.todayFocus);
      expect(
        find.byKey(const Key('focus-calendar-selected-day')),
        findsNothing,
      );

      await _tapKey(tester, 'focus-calendar-mode-week');
      expect(
        _textByKey(tester, 'focus-calendar-title'),
        '2026年12月28日 – 2027年1月3日',
      );
      expect(_textByKey(tester, 'focus-calendar-total-value'), '1 小时 5 分钟');
      expect(_textByKey(tester, 'focus-calendar-total-label'), Tk.weekFocus);
      expect(find.text('12/28'), findsOneWidget);
      expect(find.text('1/2'), findsOneWidget);
      expect(find.text('10分'), findsOneWidget);
      expect(find.text('15分'), findsOneWidget);
      expect(find.text('35分'), findsOneWidget);
      expect(find.text('5分'), findsOneWidget);
      expect(find.text('30分'), findsNothing);
      expect(_textByKey(tester, 'focus-calendar-selected-date'), '12月30日');
      expect(_textByKey(tester, 'focus-calendar-selected-day-value'), '35 分钟');

      await _tapKey(tester, 'focus-calendar-mode-month');
      expect(_textByKey(tester, 'focus-calendar-title'), '2026年12月');
      expect(_textByKey(tester, 'focus-calendar-total-value'), '1 小时 30 分钟');
      expect(_textByKey(tester, 'focus-calendar-total-label'), Tk.monthFocus);
      expect(find.text('30分'), findsOneWidget);
      expect(find.text('1/2'), findsNothing);
      expect(find.text('30'), findsOneWidget);

      await _tapKey(tester, 'focus-calendar-mode-day');
      expect(_textByKey(tester, 'focus-calendar-title'), '2026年12月30日');
      expect(_textByKey(tester, 'focus-calendar-total-value'), '35 分钟');
      expect(_textByKey(tester, 'focus-calendar-total-label'), Tk.todayFocus);
    });

    testWidgets('tapping a day updates detail and drills into that day', (
      tester,
    ) async {
      await _pumpCalendar(tester, history: _seededHistory());
      await _tapKey(tester, 'focus-calendar-mode-month');

      await _tapKey(tester, 'focus-calendar-day-2026-12-28');
      expect(_textByKey(tester, 'focus-calendar-selected-date'), '12月28日');
      expect(_textByKey(tester, 'focus-calendar-selected-day-value'), '10 分钟');
      // Selecting a day in month view must not change the month's total.
      expect(_textByKey(tester, 'focus-calendar-total-value'), '1 小时 30 分钟');

      await _tapKey(tester, 'focus-calendar-view-day');
      expect(_textByKey(tester, 'focus-calendar-title'), '2026年12月28日');
      expect(_textByKey(tester, 'focus-calendar-total-value'), '10 分钟');
      expect(_textByKey(tester, 'focus-calendar-total-label'), Tk.dayFocus);
      expect(
        find.byKey(const Key('focus-calendar-selected-day')),
        findsNothing,
      );

      await _tapKey(tester, 'focus-calendar-previous');
      expect(_textByKey(tester, 'focus-calendar-title'), '2026年12月27日');
      expect(_textByKey(tester, 'focus-calendar-total-value'), '30 分钟');

      await _tapKey(tester, 'focus-calendar-next');
      expect(_textByKey(tester, 'focus-calendar-title'), '2026年12月28日');
      expect(_textByKey(tester, 'focus-calendar-total-value'), '10 分钟');

      await _tapKey(tester, 'focus-calendar-today');
      expect(_textByKey(tester, 'focus-calendar-title'), '2026年12月30日');
      expect(_textByKey(tester, 'focus-calendar-total-value'), '35 分钟');
      expect(_textByKey(tester, 'focus-calendar-total-label'), Tk.todayFocus);
    });

    testWidgets(
      'previous and next move whole weeks or months across boundaries',
      (tester) async {
        await _pumpCalendar(tester, history: _seededHistory());

        await _tapKey(tester, 'focus-calendar-next');
        expect(_textByKey(tester, 'focus-calendar-title'), '2026年12月31日');
        expect(_textByKey(tester, 'focus-calendar-total-value'), '0 分钟');
        expect(_textByKey(tester, 'focus-calendar-total-label'), Tk.dayFocus);
        await _tapKey(tester, 'focus-calendar-previous');
        expect(_textByKey(tester, 'focus-calendar-total-value'), '35 分钟');

        await _tapKey(tester, 'focus-calendar-mode-week');
        await _tapKey(tester, 'focus-calendar-next');
        expect(_textByKey(tester, 'focus-calendar-title'), '1月4日 – 10日');
        expect(_textByKey(tester, 'focus-calendar-total-value'), '0 分钟');
        expect(
          _textByKey(tester, 'focus-calendar-total-label'),
          Tk.selectedWeekFocus,
        );
        await _tapKey(tester, 'focus-calendar-previous');
        expect(
          _textByKey(tester, 'focus-calendar-title'),
          '2026年12月28日 – 2027年1月3日',
        );
        expect(_textByKey(tester, 'focus-calendar-total-value'), '1 小时 5 分钟');

        await _tapKey(tester, 'focus-calendar-mode-month');
        await _tapKey(tester, 'focus-calendar-next');
        expect(_textByKey(tester, 'focus-calendar-title'), '2027年1月');
        expect(_textByKey(tester, 'focus-calendar-total-value'), '5 分钟');
        expect(
          _textByKey(tester, 'focus-calendar-total-label'),
          Tk.selectedMonthFocus,
        );

        await _tapKey(tester, 'focus-calendar-today');
        expect(_textByKey(tester, 'focus-calendar-title'), '2026年12月');
        expect(_textByKey(tester, 'focus-calendar-total-value'), '1 小时 30 分钟');
        expect(_textByKey(tester, 'focus-calendar-total-label'), Tk.monthFocus);
      },
    );
  });
}
