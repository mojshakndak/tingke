import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/tingke_strings.dart';
import 'focus_history_calendar.dart';
import 'focus_timer.dart';

/// Focus-time history for the selected day, week or month.
///
/// The period total always follows [FocusHistoryCalendarState.selectedDate].
/// Week and month views also list each day's contribution; tapping a day
/// selects it, and "view this day" drills down without losing that selection.
class FocusHistoryCalendarWidget extends ConsumerStatefulWidget {
  const FocusHistoryCalendarWidget({super.key, required this.history});

  final FocusHistory history;

  @override
  ConsumerState<FocusHistoryCalendarWidget> createState() =>
      _FocusHistoryCalendarWidgetState();
}

class _FocusHistoryCalendarWidgetState
    extends ConsumerState<FocusHistoryCalendarWidget>
    with WidgetsBindingObserver {
  Timer? _dayRollover;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scheduleDayRollover();
    // The provider can outlive this tab. Re-read the real day once the first
    // frame is safe to update, in case the tab was reopened on a later date.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _refreshDay();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshDay();
  }

  void _refreshDay() {
    if (!mounted) return;
    ref.read(focusHistoryCalendarProvider.notifier).refreshToday();
    _scheduleDayRollover();
  }

  void _scheduleDayRollover() {
    _dayRollover?.cancel();
    final now = DateTime.now();
    final midnight = DateTime(now.year, now.month, now.day + 1);
    _dayRollover = Timer(
      midnight.difference(now) + const Duration(milliseconds: 50),
      _refreshDay,
    );
  }

  @override
  void dispose() {
    _dayRollover?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(focusHistoryCalendarProvider);
    final notifier = ref.read(focusHistoryCalendarProvider.notifier);
    final period = focusHistoryPeriod(state.viewMode, state.selectedDate);
    final history = widget.history;
    final totalSeconds = focusSecondsInPeriod(history, period);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                _periodTitle(state, period),
                key: const Key('focus-calendar-title'),
                style: Theme.of(context).textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            TextButton(
              key: const Key('focus-calendar-today'),
              onPressed: notifier.jumpToToday,
              child: const Text(Tk.backToToday),
            ),
          ],
        ),
        const SizedBox(height: 4),
        SegmentedButton<FocusHistoryViewMode>(
          key: const Key('focus-calendar-mode-switcher'),
          showSelectedIcon: false,
          style: const ButtonStyle(visualDensity: VisualDensity.compact),
          segments: const [
            ButtonSegment(
              value: FocusHistoryViewMode.day,
              label: Text(Tk.dayStats, key: Key('focus-calendar-mode-day')),
            ),
            ButtonSegment(
              value: FocusHistoryViewMode.week,
              label: Text(Tk.weekStats, key: Key('focus-calendar-mode-week')),
            ),
            ButtonSegment(
              value: FocusHistoryViewMode.month,
              label: Text(Tk.monthStats, key: Key('focus-calendar-mode-month')),
            ),
          ],
          selected: {state.viewMode},
          onSelectionChanged: (selection) {
            if (selection.isNotEmpty) {
              notifier.setViewMode(selection.first);
            }
          },
        ),
        const SizedBox(height: 12),
        _PeriodTotalCard(
          totalSeconds: totalSeconds,
          label: _periodFocusLabel(state, period),
          onPrevious: notifier.prevPeriod,
          onNext: notifier.nextPeriod,
        ),
        if (state.viewMode != FocusHistoryViewMode.day) ...[
          const SizedBox(height: 16),
          _CalendarGrid(
            history: history,
            mode: state.viewMode,
            period: period,
            selectedDate: state.selectedDate,
            today: state.today,
            onDaySelected: notifier.selectDate,
          ),
          const SizedBox(height: 12),
          _SelectedDaySummary(
            date: state.selectedDate,
            seconds: history.secondsOn(state.selectedDate),
            onViewDay: () => notifier.setViewMode(FocusHistoryViewMode.day),
          ),
        ],
      ],
    );
  }
}

class _PeriodTotalCard extends StatelessWidget {
  const _PeriodTotalCard({
    required this.totalSeconds,
    required this.label,
    required this.onPrevious,
    required this.onNext,
  });

  final int totalSeconds;
  final String label;
  final VoidCallback onPrevious;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Card(
      key: const Key('focus-calendar-total'),
      margin: EdgeInsets.zero,
      color: cs.primaryContainer.withValues(alpha: 0.55),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        child: Row(
          children: [
            IconButton(
              key: const Key('focus-calendar-previous'),
              tooltip: Tk.previousPeriod,
              onPressed: onPrevious,
              icon: const Icon(Icons.chevron_left_rounded),
            ),
            Expanded(
              child: Column(
                children: [
                  Text(
                    Tk.focusDuration(totalSeconds),
                    key: const Key('focus-calendar-total-value'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: cs.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    label,
                    key: const Key('focus-calendar-total-label'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: textTheme.bodyMedium?.copyWith(
                      color: cs.onPrimaryContainer,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              key: const Key('focus-calendar-next'),
              tooltip: Tk.nextPeriod,
              onPressed: onNext,
              icon: const Icon(Icons.chevron_right_rounded),
            ),
          ],
        ),
      ),
    );
  }
}

class _CalendarGrid extends StatelessWidget {
  const _CalendarGrid({
    required this.history,
    required this.mode,
    required this.period,
    required this.selectedDate,
    required this.today,
    required this.onDaySelected,
  });

  final FocusHistory history;
  final FocusHistoryViewMode mode;
  final FocusHistoryPeriod period;
  final DateTime selectedDate;
  final DateTime today;
  final ValueChanged<DateTime> onDaySelected;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final labelStyle = Theme.of(context).textTheme.labelSmall
        ?.copyWith(color: cs.onSurfaceVariant, fontWeight: FontWeight.w700);
    final leadingBlanks = mode == FocusHistoryViewMode.month
        ? period.start.weekday - DateTime.monday
        : 0;
    final slotCount = ((leadingBlanks + period.days.length + 6) ~/ 7) * 7;
    final showMonth = mode == FocusHistoryViewMode.week;

    return Column(
      children: [
        Row(
          children: _spaceEvenly([
            for (final name in Tk.weekdayNames)
              Text(name, maxLines: 1, style: labelStyle),
          ]),
        ),
        const SizedBox(height: 6),
        for (var rowStart = 0; rowStart < slotCount; rowStart += 7)
          Padding(
            padding: EdgeInsets.only(top: rowStart == 0 ? 0 : 4),
            child: Row(
              children: _spaceEvenly([
                for (var column = 0; column < 7; column++)
                  _buildSlot(rowStart + column, leadingBlanks, showMonth),
              ]),
            ),
          ),
      ],
    );
  }

  Widget _buildSlot(int slot, int leadingBlanks, bool showMonth) {
    final dayIndex = slot - leadingBlanks;
    if (dayIndex < 0 || dayIndex >= period.days.length) {
      return const SizedBox(height: 56);
    }
    final day = period.days[dayIndex];
    return _CalendarDayCell(
      date: day,
      seconds: history.secondsOn(day),
      isSelected: isSameCalendarDay(day, selectedDate),
      isToday: isSameCalendarDay(day, today),
      showMonth: showMonth,
      onTap: () => onDaySelected(day),
    );
  }

  List<Widget> _spaceEvenly(List<Widget> cells) {
    return [
      for (var index = 0; index < cells.length; index++) ...[
        if (index > 0) const SizedBox(width: 4),
        Expanded(child: cells[index]),
      ],
    ];
  }
}

class _CalendarDayCell extends StatelessWidget {
  const _CalendarDayCell({
    required this.date,
    required this.seconds,
    required this.isSelected,
    required this.isToday,
    required this.showMonth,
    required this.onTap,
  });

  final DateTime date;
  final int seconds;
  final bool isSelected;
  final bool isToday;
  final bool showMonth;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final foreground = isSelected ? cs.onPrimaryContainer : cs.onSurface;
    final durationColor = isSelected
        ? cs.onPrimaryContainer
        : seconds > 0
        ? cs.primary
        : cs.onSurfaceVariant.withValues(alpha: 0.55);
    final borderColor = isSelected || isToday
        ? cs.primary
        : cs.outlineVariant.withValues(alpha: 0.65);
    final backgroundColor = isSelected
        ? cs.primaryContainer
        : seconds > 0
        ? cs.surfaceContainerHigh
        : cs.surfaceContainerLow;
    final dayLabel = showMonth ? '${date.month}/${date.day}' : '${date.day}';

    return Semantics(
      button: true,
      selected: isSelected,
      label: Tk.focusDaySemantics(date.month, date.day, seconds),
      child: Material(
        color: backgroundColor,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: borderColor, width: isSelected ? 1.6 : 1),
        ),
        child: InkWell(
          key: ValueKey<String>('focus-calendar-day-${_dayKey(date)}'),
          onTap: onTap,
          child: SizedBox(
            height: 56,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 5),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    dayLabel,
                    maxLines: 1,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      height: 1.1,
                      fontSize: showMonth ? 10 : 12,
                      fontWeight: isSelected || isToday
                          ? FontWeight.w800
                          : FontWeight.w600,
                      color: foreground,
                    ),
                  ),
                  const SizedBox(height: 4),
                  SizedBox(
                    width: double.infinity,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        Tk.focusDurationCompact(seconds),
                        maxLines: 1,
                        style: TextStyle(
                          height: 1,
                          fontSize: 10,
                          fontWeight: seconds > 0
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: durationColor,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SelectedDaySummary extends StatelessWidget {
  const _SelectedDaySummary({
    required this.date,
    required this.seconds,
    required this.onViewDay,
  });

  final DateTime date;
  final int seconds;
  final VoidCallback onViewDay;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Container(
      key: const Key('focus-calendar-selected-day'),
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(Icons.event_available_rounded, size: 20, color: cs.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  Tk.monthDay(date.month, date.day),
                  key: const Key('focus-calendar-selected-date'),
                  style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  Tk.focusDuration(seconds),
                  key: const Key('focus-calendar-selected-day-value'),
                  style: textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            key: const Key('focus-calendar-view-day'),
            onPressed: onViewDay,
            child: const Text(Tk.viewSelectedDay),
          ),
        ],
      ),
    );
  }
}

String _dayKey(DateTime date) {
  String two(int value) => value.toString().padLeft(2, '0');
  return '${date.year}-${two(date.month)}-${two(date.day)}';
}

bool _containsDate(FocusHistoryPeriod period, DateTime date) {
  final day = calendarDate(date);
  return !day.isBefore(period.start) && day.isBefore(period.endExclusive);
}

String _periodTitle(
  FocusHistoryCalendarState state,
  FocusHistoryPeriod period,
) {
  switch (state.viewMode) {
    case FocusHistoryViewMode.day:
      final date = state.selectedDate;
      return Tk.fullDate(date.year, date.month, date.day);
    case FocusHistoryViewMode.week:
      final end = DateTime(
        period.endExclusive.year,
        period.endExclusive.month,
        period.endExclusive.day - 1,
      );
      return Tk.dateRange(
        period.start.year,
        period.start.month,
        period.start.day,
        end.year,
        end.month,
        end.day,
      );
    case FocusHistoryViewMode.month:
      final date = state.selectedDate;
      return Tk.yearMonth(date.year, date.month);
  }
}

String _periodFocusLabel(
  FocusHistoryCalendarState state,
  FocusHistoryPeriod period,
) {
  switch (state.viewMode) {
    case FocusHistoryViewMode.day:
      return isSameCalendarDay(state.selectedDate, state.today)
          ? Tk.todayFocus
          : Tk.dayFocus;
    case FocusHistoryViewMode.week:
      return _containsDate(period, state.today)
          ? Tk.weekFocus
          : Tk.selectedWeekFocus;
    case FocusHistoryViewMode.month:
      return _containsDate(period, state.today)
          ? Tk.monthFocus
          : Tk.selectedMonthFocus;
  }
}
