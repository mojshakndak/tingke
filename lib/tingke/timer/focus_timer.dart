import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../l10n/tingke_strings.dart';

enum FocusTimerMode { pomodoro, stopwatch }

enum PomodoroPhase { focus, shortBreak, longBreak }

/// One finished stretch of work. Breaks are deliberately not stored as work.
@immutable
class FocusSession {
  const FocusSession({
    required this.id,
    required this.mode,
    required this.startedAt,
    required this.endedAt,
    required this.durationSeconds,
    required this.completed,
  });

  final String id;
  final FocusTimerMode mode;
  final DateTime startedAt;
  final DateTime endedAt;
  final int durationSeconds;
  final bool completed;

  Map<String, dynamic> toJson() => {
    'id': id,
    'mode': mode.name,
    'startedAt': startedAt.millisecondsSinceEpoch,
    'endedAt': endedAt.millisecondsSinceEpoch,
    'durationSeconds': durationSeconds,
    'completed': completed,
  };

  static FocusSession? fromJson(dynamic value) {
    if (value is! Map) return null;
    final modeName = value['mode']?.toString();
    final mode = FocusTimerMode.values
        .where((item) => item.name == modeName)
        .firstOrNull;
    final startedMs = _intOf(value['startedAt']);
    final endedMs = _intOf(value['endedAt']);
    final seconds = _intOf(value['durationSeconds']);
    if (mode == null ||
        startedMs == null ||
        endedMs == null ||
        seconds == null) {
      return null;
    }
    return FocusSession(
      id: value['id']?.toString() ?? '$startedMs-$endedMs',
      mode: mode,
      startedAt: DateTime.fromMillisecondsSinceEpoch(startedMs),
      endedAt: DateTime.fromMillisecondsSinceEpoch(endedMs),
      durationSeconds: seconds.clamp(0, 1 << 31),
      completed: value['completed'] == true,
    );
  }
}

/// Visible session details plus anonymous daily totals for cleared records.
@immutable
class FocusHistory {
  const FocusHistory({this.sessions = const <FocusSession>[]})
    : _clearedSecondsByDay = const <String, int>{},
      _clearedCompleted = 0;

  const FocusHistory._(
    this.sessions,
    this._clearedSecondsByDay,
    this._clearedCompleted,
  );

  final List<FocusSession> sessions;
  final Map<String, int> _clearedSecondsByDay;
  final int _clearedCompleted;

  static String _localDay(DateTime timestamp) {
    final date = timestamp.toLocal();
    return '${date.year}-${date.month}-${date.day}';
  }

  int secondsOn(DateTime date) {
    final day = _localDay(date);
    var seconds = _clearedSecondsByDay[day] ?? 0;
    for (final session in sessions) {
      if (_localDay(session.startedAt) == day) {
        seconds += session.durationSeconds;
      }
    }
    return seconds;
  }

  int get totalSeconds =>
      _clearedSecondsByDay.values.fold(0, (sum, seconds) => sum + seconds) +
      sessions.fold(0, (sum, session) => sum + session.durationSeconds);

  int get completedCount =>
      _clearedCompleted + sessions.where((session) => session.completed).length;

  FocusHistory withSession(FocusSession session) => FocusHistory._(
    List.unmodifiable([session, ...sessions]),
    _clearedSecondsByDay,
    _clearedCompleted,
  );

  FocusHistory withoutSessions() {
    if (sessions.isEmpty) return this;
    final daily = Map<String, int>.of(_clearedSecondsByDay);
    for (final session in sessions) {
      final day = _localDay(session.startedAt);
      daily[day] = (daily[day] ?? 0) + session.durationSeconds;
    }
    return FocusHistory._(const [], Map.unmodifiable(daily), completedCount);
  }

  Map<String, dynamic> toJson() => {
    'sessions': sessions.map((session) => session.toJson()).toList(),
    'clearedSecondsByDay': _clearedSecondsByDay,
    'clearedCompleted': _clearedCompleted,
  };

  static FocusHistory fromJson(dynamic value) {
    // The first version stored only a list at the same key. Each old session
    // remains visible and counts once until the user clears its details.
    final rawSessions = value is Map ? value['sessions'] : value;
    final sessions = rawSessions is List
        ? List<FocusSession>.unmodifiable(
            rawSessions.map(FocusSession.fromJson).whereType<FocusSession>(),
          )
        : const <FocusSession>[];
    final rawDaily = value is Map ? value['clearedSecondsByDay'] : null;
    final daily = <String, int>{};
    if (rawDaily is Map) {
      for (final entry in rawDaily.entries) {
        final day = entry.key;
        final seconds = entry.value;
        if (day is String && seconds is int && seconds >= 0) {
          daily[day] = seconds;
        }
      }
    }
    final completed = value is Map ? value['clearedCompleted'] : null;
    return FocusHistory._(
      sessions,
      Map.unmodifiable(daily),
      completed is int && completed >= 0 ? completed : 0,
    );
  }
}

abstract class FocusStorage {
  Future<FocusHistory> loadHistory();

  Future<void> saveHistory(FocusHistory history);

  Future<Map<String, dynamic>?> loadTimer();

  Future<void> saveTimer(Map<String, dynamic>? timer);
}

class HiveFocusStorage implements FocusStorage {
  static const boxName = 'tingke_focus_v1';
  static const _sessionsKey = 'sessions_v1';
  static const _timerKey = 'timer_v1';

  Future<Box<dynamic>> _box() => Hive.openBox<dynamic>(boxName);

  @override
  Future<FocusHistory> loadHistory() async {
    final box = await _box();
    final raw = box.get(_sessionsKey);
    if (raw is! String || raw.isEmpty) return const FocusHistory();
    try {
      return FocusHistory.fromJson(jsonDecode(raw));
    } catch (error) {
      debugPrint('Tingke: failed to read focus sessions: $error');
      return const FocusHistory();
    }
  }

  @override
  Future<void> saveHistory(FocusHistory history) async {
    final box = await _box();
    // Clear the details and preserve their totals in a single write.
    await box.put(_sessionsKey, jsonEncode(history.toJson()));
  }

  @override
  Future<Map<String, dynamic>?> loadTimer() async {
    final box = await _box();
    final raw = box.get(_timerKey);
    if (raw is! String || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
    } catch (error) {
      debugPrint('Tingke: failed to read focus timer state: $error');
      return null;
    }
  }

  @override
  Future<void> saveTimer(Map<String, dynamic>? timer) async {
    final box = await _box();
    if (timer == null) {
      await box.delete(_timerKey);
    } else {
      await box.put(_timerKey, jsonEncode(timer));
    }
  }
}

class MemoryFocusStorage implements FocusStorage {
  MemoryFocusStorage({
    List<FocusSession>? sessions,
    Map<String, dynamic>? timer,
  }) : _history = FocusHistory(
         sessions: List.unmodifiable(sessions ?? const []),
       ),
       timer = timer == null ? null : Map<String, dynamic>.from(timer);

  FocusHistory _history;
  Map<String, dynamic>? timer;

  @override
  Future<FocusHistory> loadHistory() async => _history;

  @override
  Future<void> saveHistory(FocusHistory history) async {
    _history = history;
  }

  @override
  Future<Map<String, dynamic>?> loadTimer() async =>
      timer == null ? null : Map<String, dynamic>.from(timer!);

  @override
  Future<void> saveTimer(Map<String, dynamic>? value) async {
    timer = value == null ? null : Map<String, dynamic>.from(value);
  }
}

class FocusTimerState {
  const FocusTimerState({
    this.initialized = false,
    this.mode = FocusTimerMode.pomodoro,
    this.phase = PomodoroPhase.focus,
    this.isRunning = false,
    this.elapsed = Duration.zero,
    this.remaining = defaultFocus,
    this.phaseDuration = defaultFocus,
    this.completedInCycle = 0,
    this.history = const FocusHistory(),
    this.error,
  });

  static const Duration defaultFocus = Duration(minutes: 25);
  static const Duration shortBreak = Duration(minutes: 5);
  static const Duration longBreak = Duration(minutes: 15);
  static const int focusesPerLongBreak = 4;

  final bool initialized;
  final FocusTimerMode mode;
  final PomodoroPhase phase;
  final bool isRunning;
  final Duration elapsed;
  final Duration remaining;
  final Duration phaseDuration;
  final int completedInCycle;
  final FocusHistory history;
  final String? error;

  List<FocusSession> get sessions => history.sessions;

  bool get hasProgress => elapsed > Duration.zero;

  bool get isBreak =>
      mode == FocusTimerMode.pomodoro && phase != PomodoroPhase.focus;

  double get progress {
    if (mode == FocusTimerMode.stopwatch) return 0;
    if (phaseDuration.inMilliseconds <= 0) return 0;
    return (elapsed.inMilliseconds / phaseDuration.inMilliseconds).clamp(0, 1);
  }

  FocusTimerState copyWith({
    bool? initialized,
    FocusTimerMode? mode,
    PomodoroPhase? phase,
    bool? isRunning,
    Duration? elapsed,
    Duration? remaining,
    Duration? phaseDuration,
    int? completedInCycle,
    FocusHistory? history,
    String? Function()? error,
  }) {
    return FocusTimerState(
      initialized: initialized ?? this.initialized,
      mode: mode ?? this.mode,
      phase: phase ?? this.phase,
      isRunning: isRunning ?? this.isRunning,
      elapsed: elapsed ?? this.elapsed,
      remaining: remaining ?? this.remaining,
      phaseDuration: phaseDuration ?? this.phaseDuration,
      completedInCycle: completedInCycle ?? this.completedInCycle,
      history: history ?? this.history,
      error: error != null ? error() : this.error,
    );
  }
}

class FocusTimerNotifier extends StateNotifier<FocusTimerState> {
  FocusTimerNotifier({
    FocusStorage? storage,
    DateTime Function()? clock,
    bool scheduleTicker = true,
  }) : _storage = storage ?? HiveFocusStorage(),
       _clock = clock ?? DateTime.now,
       _autoTicker = scheduleTicker,
       super(const FocusTimerState()) {
    ready = _restore();
  }

  final FocusStorage _storage;
  final DateTime Function() _clock;
  final bool _autoTicker;
  late final Future<void> ready;
  Future<void> _pendingSave = Future<void>.value();

  Timer? _ticker;
  Duration _accumulated = Duration.zero;
  DateTime? _segmentStartedAt;
  DateTime? _endsAt;
  DateTime? _sessionStartedAt;
  int _completedInCycle = 0;

  DateTime _now() => _clock();

  Future<void> _restore() async {
    try {
      final history = await _storage.loadHistory();
      final saved = await _storage.loadTimer();
      if (!mounted) return;
      if (saved == null) {
        state = FocusTimerState(initialized: true, history: history);
        return;
      }
      final mode = FocusTimerMode.values
          .where((item) => item.name == saved['mode'])
          .firstOrNull;
      final phase = PomodoroPhase.values
          .where((item) => item.name == saved['phase'])
          .firstOrNull;
      if (mode == null || phase == null) {
        state = FocusTimerState(initialized: true, history: history);
        return;
      }
      _completedInCycle = (_intOf(saved['completedInCycle']) ?? 0).clamp(
        0,
        FocusTimerState.focusesPerLongBreak - 1,
      );
      _accumulated = Duration(
        milliseconds: _intOf(saved['accumulatedMs']) ?? 0,
      );
      _segmentStartedAt = _dateOf(saved['segmentStartedAt']);
      _endsAt = _dateOf(saved['endsAt']);
      _sessionStartedAt = _dateOf(saved['sessionStartedAt']);
      final wasRunning = saved['isRunning'] == true;
      final now = _now();
      final phaseDuration = _phaseLengthFor(mode, phase);
      Duration elapsed;
      Duration remaining;
      if (mode == FocusTimerMode.stopwatch) {
        elapsed = _accumulated;
        remaining = Duration.zero;
        if (wasRunning && _segmentStartedAt != null) {
          elapsed += now.difference(_segmentStartedAt!);
        }
      } else if (wasRunning && _endsAt != null) {
        remaining = _endsAt!.difference(now);
        if (remaining <= Duration.zero && phase == PomodoroPhase.focus) {
          state = FocusTimerState(
            initialized: true,
            mode: mode,
            phase: phase,
            phaseDuration: phaseDuration,
            completedInCycle: _completedInCycle,
            history: history,
          );
          await _completePhase(_endsAt!);
          return;
        }
        if (remaining <= Duration.zero) {
          remaining = Duration.zero;
        }
        elapsed = phaseDuration - remaining;
      } else {
        elapsed =
            phaseDuration -
            (Duration(
              milliseconds:
                  _intOf(saved['remainingMs']) ?? phaseDuration.inMilliseconds,
            ));
        elapsed = _clampDuration(elapsed, Duration.zero, phaseDuration);
        remaining = phaseDuration - elapsed;
      }
      if (mode == FocusTimerMode.stopwatch) {
        elapsed = _clampDuration(
          elapsed,
          Duration.zero,
          const Duration(days: 3650),
        );
      }
      final stillRunning =
          wasRunning &&
          (mode == FocusTimerMode.stopwatch
              ? _segmentStartedAt != null
              : _endsAt != null && remaining > Duration.zero);
      if (!stillRunning) {
        _segmentStartedAt = null;
        _endsAt = null;
      }
      if (mounted) {
        state = FocusTimerState(
          initialized: true,
          mode: mode,
          phase: phase,
          isRunning: stillRunning,
          elapsed: elapsed,
          remaining: remaining,
          phaseDuration: phaseDuration,
          completedInCycle: _completedInCycle,
          history: history,
        );
      }
      if (stillRunning) _startTicker();
    } catch (error, stack) {
      debugPrint('Tingke: focus timer restore failed: $error\n$stack');
      if (mounted) {
        state = const FocusTimerState(
          initialized: true,
          error: Tk.focusReadError,
        );
      }
    }
  }

  Duration _phaseLengthFor(FocusTimerMode mode, PomodoroPhase phase) {
    if (mode == FocusTimerMode.stopwatch) return Duration.zero;
    return switch (phase) {
      PomodoroPhase.focus => FocusTimerState.defaultFocus,
      PomodoroPhase.shortBreak => FocusTimerState.shortBreak,
      PomodoroPhase.longBreak => FocusTimerState.longBreak,
    };
  }

  void _resetWorkFields() {
    _accumulated = Duration.zero;
    _segmentStartedAt = null;
    _endsAt = null;
    _sessionStartedAt = null;
  }

  void _stopTicker() {
    _ticker?.cancel();
    _ticker = null;
  }

  void _startTicker() {
    if (!_autoTicker || !state.isRunning) return;
    _stopTicker();
    _ticker = Timer.periodic(const Duration(milliseconds: 200), (_) {
      _refreshFromClock();
    });
  }

  /// Updates derived display values from the wall clock and completes a
  /// pomodoro when its end time has passed. Called by the ticker and tests.
  @visibleForTesting
  void refreshFromClock() {
    if (!state.isRunning) return;
    _refreshFromClock();
  }

  void _refreshFromClock() {
    if (!state.isRunning || !mounted) return;
    final now = _now();
    if (state.mode == FocusTimerMode.pomodoro) {
      final end = _endsAt;
      if (end == null) return;
      final remaining = end.difference(now);
      if (remaining <= Duration.zero) {
        unawaited(_completePhase(end));
        return;
      }
      state = state.copyWith(
        remaining: remaining,
        elapsed: state.phaseDuration - remaining,
      );
    } else {
      final started = _segmentStartedAt;
      if (started == null) return;
      final elapsed = _accumulated + now.difference(started);
      state = state.copyWith(elapsed: elapsed);
    }
  }

  Future<void> setMode(FocusTimerMode mode) async {
    if (!state.initialized || state.mode == mode) return;
    if (state.isRunning || state.hasProgress) return;
    _stopTicker();
    _resetWorkFields();
    _completedInCycle = 0;
    state = FocusTimerState(
      initialized: true,
      mode: mode,
      phase: PomodoroPhase.focus,
      remaining: mode == FocusTimerMode.pomodoro
          ? FocusTimerState.defaultFocus
          : Duration.zero,
      phaseDuration: mode == FocusTimerMode.pomodoro
          ? FocusTimerState.defaultFocus
          : Duration.zero,
      history: state.history,
    );
    await _persist();
  }

  Future<void> start() async {
    if (!state.initialized || state.isRunning) return;
    if (state.mode == FocusTimerMode.pomodoro &&
        state.remaining <= Duration.zero) {
      return;
    }
    final now = _now();
    _segmentStartedAt = now;
    if (state.mode == FocusTimerMode.pomodoro) {
      _endsAt = now.add(state.remaining);
      if (state.phase == PomodoroPhase.focus && _sessionStartedAt == null) {
        _sessionStartedAt = now;
      }
    }
    state = state.copyWith(isRunning: true, error: () => null);
    _startTicker();
    _refreshFromClock();
    await _persist();
  }

  Future<void> pause() async {
    if (!state.isRunning || !state.initialized) return;
    final now = _now();
    if (state.mode == FocusTimerMode.pomodoro) {
      final end = _endsAt;
      if (end == null) return;
      final remaining = end.difference(now);
      if (remaining <= Duration.zero) {
        await _completePhase(end);
        return;
      }
      _accumulated = state.phaseDuration - remaining;
      _endsAt = null;
      _segmentStartedAt = null;
      _stopTicker();
      state = state.copyWith(
        isRunning: false,
        remaining: remaining,
        elapsed: _accumulated,
      );
    } else {
      final started = _segmentStartedAt;
      if (started == null) return;
      _accumulated += now.difference(started);
      _segmentStartedAt = null;
      _stopTicker();
      state = state.copyWith(isRunning: false, elapsed: _accumulated);
    }
    await _persist();
  }

  Future<void> _completePhase(DateTime at) async {
    if (!mounted) return;
    _stopTicker();
    final previous = state;
    final wasFocus = previous.phase == PomodoroPhase.focus;
    if (wasFocus) {
      final session = FocusSession(
        id: '${at.microsecondsSinceEpoch}-${previous.sessions.length}',
        mode: FocusTimerMode.pomodoro,
        startedAt: _sessionStartedAt ?? at.subtract(previous.phaseDuration),
        endedAt: at,
        durationSeconds: previous.phaseDuration.inSeconds,
        completed: true,
      );
      _completedInCycle += 1;
      final longBreak =
          _completedInCycle >= FocusTimerState.focusesPerLongBreak;
      if (longBreak) _completedInCycle = 0;
      final nextPhase = longBreak
          ? PomodoroPhase.longBreak
          : PomodoroPhase.shortBreak;
      final nextDuration = longBreak
          ? FocusTimerState.longBreak
          : FocusTimerState.shortBreak;
      _resetWorkFields();
      state = previous.copyWith(
        phase: nextPhase,
        phaseDuration: nextDuration,
        remaining: nextDuration,
        elapsed: Duration.zero,
        isRunning: false,
        completedInCycle: _completedInCycle,
        history: previous.history.withSession(session),
        error: () => null,
      );
    } else {
      _resetWorkFields();
      state = previous.copyWith(
        phase: PomodoroPhase.focus,
        phaseDuration: FocusTimerState.defaultFocus,
        remaining: FocusTimerState.defaultFocus,
        elapsed: Duration.zero,
        isRunning: false,
        completedInCycle: _completedInCycle,
        error: () => null,
      );
    }
    unawaited(_notifyFinished());
    await _persist();
  }

  Future<void> _notifyFinished() async {
    try {
      await SystemSound.play(SystemSoundType.alert);
      await HapticFeedback.heavyImpact();
    } catch (_) {
      // A device without a ringer or haptics still completes the timer.
    }
  }

  /// Ends the current focus/stopwatch and stores the elapsed time. Ending a
  /// break simply skips it.
  Future<void> finishCurrent() async {
    if (!state.initialized) return;
    final now = _now();
    if (state.mode == FocusTimerMode.stopwatch) {
      final elapsed =
          _accumulated +
          (state.isRunning && _segmentStartedAt != null
              ? now.difference(_segmentStartedAt!)
              : Duration.zero);
      if (elapsed.inSeconds < 1) {
        await _resetCurrent();
        return;
      }
      _stopTicker();
      _resetWorkFields();
      final session = FocusSession(
        id: '${now.microsecondsSinceEpoch}-${state.sessions.length}',
        mode: FocusTimerMode.stopwatch,
        startedAt: now.subtract(elapsed),
        endedAt: now,
        durationSeconds: elapsed.inSeconds,
        completed: false,
      );
      state = state.copyWith(
        isRunning: false,
        elapsed: Duration.zero,
        remaining: Duration.zero,
        history: state.history.withSession(session),
        error: () => null,
      );
      await _persist();
      return;
    }

    if (state.phase != PomodoroPhase.focus) {
      await _skipBreak();
      return;
    }
    final elapsed = state.isRunning && _endsAt != null
        ? state.phaseDuration - _endsAt!.difference(now)
        : state.elapsed;
    if (elapsed.inSeconds < 1) {
      await _resetCurrent();
      return;
    }
    _stopTicker();
    final started = _sessionStartedAt ?? now.subtract(elapsed);
    _resetWorkFields();
    final session = FocusSession(
      id: '${now.microsecondsSinceEpoch}-${state.sessions.length}',
      mode: FocusTimerMode.pomodoro,
      startedAt: started,
      endedAt: now,
      durationSeconds: elapsed.inSeconds,
      completed: false,
    );
    state = state.copyWith(
      phase: PomodoroPhase.focus,
      phaseDuration: FocusTimerState.defaultFocus,
      remaining: FocusTimerState.defaultFocus,
      elapsed: Duration.zero,
      isRunning: false,
      completedInCycle: _completedInCycle,
      history: state.history.withSession(session),
      error: () => null,
    );
    await _persist();
  }

  Future<void> _skipBreak() async {
    _stopTicker();
    _resetWorkFields();
    state = state.copyWith(
      phase: PomodoroPhase.focus,
      phaseDuration: FocusTimerState.defaultFocus,
      remaining: FocusTimerState.defaultFocus,
      elapsed: Duration.zero,
      isRunning: false,
      completedInCycle: _completedInCycle,
    );
    await _persist();
  }

  Future<void> _resetCurrent() async {
    _stopTicker();
    _resetWorkFields();
    if (state.mode == FocusTimerMode.stopwatch) {
      state = state.copyWith(
        isRunning: false,
        elapsed: Duration.zero,
        remaining: Duration.zero,
      );
    } else {
      final duration = state.phase == PomodoroPhase.focus
          ? FocusTimerState.defaultFocus
          : state.phaseDuration;
      state = state.copyWith(
        isRunning: false,
        elapsed: Duration.zero,
        remaining: duration,
        phaseDuration: duration,
        completedInCycle: _completedInCycle,
      );
    }
    await _persist();
  }

  Future<void> clearSessions() async {
    if (!mounted || !state.initialized || state.sessions.isEmpty) return;
    state = state.copyWith(
      history: state.history.withoutSessions(),
      error: () => null,
    );
    await _save(state.history);
  }

  Future<void> _persist() => _save(state.history, {
    'mode': state.mode.name,
    'phase': state.phase.name,
    'isRunning': state.isRunning,
    'accumulatedMs': _accumulated.inMilliseconds,
    'remainingMs': state.remaining.inMilliseconds,
    'segmentStartedAt': _segmentStartedAt?.millisecondsSinceEpoch,
    'endsAt': _endsAt?.millisecondsSinceEpoch,
    'sessionStartedAt': _sessionStartedAt?.millisecondsSinceEpoch,
    'completedInCycle': _completedInCycle,
  });

  Future<void> _save(FocusHistory history, [Map<String, dynamic>? timer]) {
    // A pending timer completion must not overwrite a later clear of records.
    _pendingSave = _pendingSave.then((_) async {
      try {
        await _storage.saveHistory(history);
        if (timer != null) await _storage.saveTimer(timer);
      } catch (error) {
        debugPrint('Tingke: focus timer persist failed: $error');
        if (mounted) {
          state = state.copyWith(error: () => Tk.focusSaveError);
        }
      }
    });
    return _pendingSave;
  }

  @override
  void dispose() {
    _stopTicker();
    super.dispose();
  }
}

final focusTimerProvider =
    StateNotifierProvider<FocusTimerNotifier, FocusTimerState>((ref) {
      return FocusTimerNotifier();
    });

int? _intOf(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '');
}

DateTime? _dateOf(dynamic value) {
  final ms = _intOf(value);
  if (ms == null || ms <= 0) return null;
  return DateTime.fromMillisecondsSinceEpoch(ms);
}

Duration _clampDuration(Duration value, Duration min, Duration max) {
  if (value < min) return min;
  if (value > max) return max;
  return value;
}
