import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'focus_timer.dart';

enum FocusHistoryViewMode { day, week, month }

/// The calendar's view mode, the currently visible period's anchor date and
/// the real "today" used for highlighting. All dates are local midnights.
@immutable
class FocusHistoryCalendarState {
  const FocusHistoryCalendarState({
    required this.today,
    required this.selectedDate,
    this.viewMode = FocusHistoryViewMode.day,
  });

  final DateTime today;
  final DateTime selectedDate;
  final FocusHistoryViewMode viewMode;

  FocusHistoryCalendarState copyWith({
    DateTime? today,
    DateTime? selectedDate,
    FocusHistoryViewMode? viewMode,
  }) {
    return FocusHistoryCalendarState(
      today: today ?? this.today,
      selectedDate: selectedDate ?? this.selectedDate,
      viewMode: viewMode ?? this.viewMode,
    );
  }
}

/// A local-date period. [endExclusive] makes range checks unambiguous and
/// [days] always contains every calendar day displayed for the period.
@immutable
class FocusHistoryPeriod {
  const FocusHistoryPeriod({
    required this.start,
    required this.endExclusive,
    required this.days,
  });

  final DateTime start;
  final DateTime endExclusive;
  final List<DateTime> days;
}

DateTime calendarDate(DateTime value) {
  final local = value.toLocal();
  return DateTime(local.year, local.month, local.day);
}

bool isSameCalendarDay(DateTime first, DateTime second) {
  final a = calendarDate(first);
  final b = calendarDate(second);
  return a == b;
}

/// Day = one date; week = Monday through Sunday; month = every day of the
/// selected month. Keeping this calculation outside the widget makes the
/// boundary rules (including cross-month and cross-year weeks) testable.
FocusHistoryPeriod focusHistoryPeriod(
  FocusHistoryViewMode mode,
  DateTime selectedDate,
) {
  final selected = calendarDate(selectedDate);
  late final DateTime start;
  late final DateTime endExclusive;
  late final List<DateTime> days;

  switch (mode) {
    case FocusHistoryViewMode.day:
      start = selected;
      endExclusive = DateTime(selected.year, selected.month, selected.day + 1);
      days = [start];
    case FocusHistoryViewMode.week:
      start = DateTime(
        selected.year,
        selected.month,
        selected.day - (selected.weekday - DateTime.monday),
      );
      endExclusive = DateTime(start.year, start.month, start.day + 7);
      days = List.unmodifiable(
        List.generate(
          7,
          (index) => DateTime(start.year, start.month, start.day + index),
        ),
      );
    case FocusHistoryViewMode.month:
      start = DateTime(selected.year, selected.month);
      endExclusive = DateTime(selected.year, selected.month + 1);
      final daysInMonth = DateTime(selected.year, selected.month + 1, 0).day;
      days = List.unmodifiable(
        List.generate(
          daysInMonth,
          (index) => DateTime(selected.year, selected.month, index + 1),
        ),
      );
  }

  return FocusHistoryPeriod(
    start: start,
    endExclusive: endExclusive,
    days: days,
  );
}

/// Sums the same per-day totals shown by the summary cards. Using
/// [FocusHistory.secondsOn] keeps cleared history (which only retains daily
/// totals) and every saved focus session, including a stopwatch or an early
/// finish, consistent with today's and all-time focus time.
int focusSecondsInPeriod(FocusHistory history, FocusHistoryPeriod period) {
  var seconds = 0;
  for (final day in period.days) {
    seconds += history.secondsOn(day);
  }
  return seconds;
}

class FocusHistoryCalendarNotifier
    extends StateNotifier<FocusHistoryCalendarState> {
  FocusHistoryCalendarNotifier({DateTime Function()? clock})
    : this._(clock ?? DateTime.now);

  FocusHistoryCalendarNotifier._(this._clock) : super(_initialState(_clock));

  final DateTime Function() _clock;

  static FocusHistoryCalendarState _initialState(DateTime Function() clock) {
    final today = calendarDate(clock());
    return FocusHistoryCalendarState(today: today, selectedDate: today);
  }

  /// Updates the highlighted day when the page stays open past midnight.
  /// If the user was viewing today, keep following today; an explicitly
  /// selected historical date stays put.
  void refreshToday() {
    final today = calendarDate(_clock());
    if (today == state.today) return;
    state = state.copyWith(
      today: today,
      selectedDate: isSameCalendarDay(state.selectedDate, state.today)
          ? today
          : state.selectedDate,
    );
  }

  void setViewMode(FocusHistoryViewMode mode) {
    if (mode == state.viewMode) return;
    state = state.copyWith(viewMode: mode);
  }

  void selectDate(DateTime date) {
    state = state.copyWith(selectedDate: calendarDate(date));
  }

  void prevPeriod() => _movePeriod(-1);

  void nextPeriod() => _movePeriod(1);

  void jumpToToday() {
    state = state.copyWith(selectedDate: state.today);
  }

  void _movePeriod(int step) {
    final selected = state.selectedDate;
    late final DateTime target;
    switch (state.viewMode) {
      case FocusHistoryViewMode.day:
        target = DateTime(selected.year, selected.month, selected.day + step);
      case FocusHistoryViewMode.week:
        target = DateTime(
          selected.year,
          selected.month,
          selected.day + step * 7,
        );
      case FocusHistoryViewMode.month:
        target = _shiftMonthClamped(selected, step);
    }
    state = state.copyWith(selectedDate: calendarDate(target));
  }

  /// Keeps the selected day-of-month where possible. For example Jan 31 moves
  /// to Feb 28 (or Feb 29 in a leap year) instead of spilling into March.
  static DateTime _shiftMonthClamped(DateTime date, int monthDelta) {
    final month = DateTime(date.year, date.month + monthDelta);
    final lastDay = DateTime(month.year, month.month + 1, 0).day;
    return DateTime(month.year, month.month, math.min(date.day, lastDay));
  }
}

final focusHistoryCalendarProvider =
    StateNotifierProvider<
      FocusHistoryCalendarNotifier,
      FocusHistoryCalendarState
    >((ref) => FocusHistoryCalendarNotifier());
