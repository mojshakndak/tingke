import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:tingke/tingke/l10n/tingke_strings.dart';
import 'package:tingke/tingke/timer/focus_timer.dart';
import 'package:tingke/tingke/timer/tingke_timer_page.dart';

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

void main() {
  test(
    'legacy Hive history survives clearing, restart and a new day',
    () async {
      final temp = await Directory.systemTemp.createTemp('tingke_focus_test_');
      Hive.init(temp.path);
      addTearDown(() async {
        await Hive.close();
        await temp.delete(recursive: true);
      });

      var now = DateTime(2026, 12, 31, 23, 30);
      final yesterday = DateTime(2026, 12, 30, 10);
      final today = DateTime(2026, 12, 31, 10);
      final box = await Hive.openBox<dynamic>(HiveFocusStorage.boxName);
      await box.put(
        'sessions_v1',
        jsonEncode([
          _session(today, 1500, completed: true).toJson(),
          _session(yesterday, 540).toJson(),
        ]),
      );

      FocusTimerNotifier openTimer() {
        final notifier = FocusTimerNotifier(
          clock: () => now,
          scheduleTicker: false,
        );
        addTearDown(notifier.dispose);
        return notifier;
      }

      final first = openTimer();
      await first.ready;
      expect(first.state.sessions, hasLength(2));
      expect(first.state.history.secondsOn(now), 1500);
      expect(first.state.history.totalSeconds, 2040);
      await first.clearSessions();
      await first.clearSessions();
      expect(first.state.sessions, isEmpty);
      expect(first.state.history.secondsOn(now), 1500);
      expect(first.state.history.totalSeconds, 2040);
      expect(first.state.history.completedCount, 1);
      await box.close();

      now = DateTime(2027, 1, 1, 8);
      final restarted = openTimer();
      await restarted.ready;
      expect(restarted.state.sessions, isEmpty);
      expect(restarted.state.history.secondsOn(now), 0);
      expect(restarted.state.history.secondsOn(today), 1500);
      expect(restarted.state.history.totalSeconds, 2040);
      expect(restarted.state.history.completedCount, 1);

      await restarted.setMode(FocusTimerMode.stopwatch);
      await restarted.start();
      now = now.add(const Duration(minutes: 2));
      await restarted.finishCurrent();
      expect(restarted.state.sessions, hasLength(1));
      expect(restarted.state.history.secondsOn(now), 120);
      expect(restarted.state.history.totalSeconds, 2160);
      await restarted.clearSessions();
      expect(restarted.state.history.secondsOn(now), 120);
      expect(restarted.state.history.totalSeconds, 2160);
      expect(restarted.state.history.completedCount, 1);
    },
  );

  test('clearing past details does not interrupt the current timer', () async {
    var now = DateTime(2026, 12, 22, 10);
    final storage = MemoryFocusStorage(
      sessions: [_session(now.subtract(const Duration(hours: 1)), 180)],
    );
    final timer = FocusTimerNotifier(
      storage: storage,
      clock: () => now,
      scheduleTicker: false,
    );
    addTearDown(timer.dispose);
    await timer.ready;
    await timer.start();
    await timer.clearSessions();
    expect(timer.state.isRunning, isTrue);
    expect(timer.state.sessions, isEmpty);
    expect(timer.state.history.totalSeconds, 180);

    now = now.add(const Duration(minutes: 1));
    await timer.finishCurrent();
    expect(timer.state.sessions, hasLength(1));
    expect(timer.state.history.totalSeconds, 240);
  });

  testWidgets('hides the top local-storage badge and keeps summary on clear', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(480, 1100));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final now = DateTime.now();
    final timer = FocusTimerNotifier(
      storage: MemoryFocusStorage(
        sessions: [_session(now, 1500, completed: true)],
      ),
      clock: () => now,
      scheduleTicker: false,
    );
    await timer.ready;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [focusTimerProvider.overrideWith((ref) => timer)],
        child: const MaterialApp(home: Scaffold(body: TingkeTimerPage())),
      ),
    );
    expect(find.text('本地保存'), findsNothing);
    expect(find.text('番茄钟或正计时'), findsNothing);
    // Today, all-time total, and the new day-history total all show 25 min.
    expect(find.text(Tk.hoursMinutes(0, 25)), findsNWidgets(3));
    expect(find.text(Tk.recordCount(1)), findsOneWidget);

    await tester.tap(find.text(Tk.clearRecords));
    await tester.pumpAndSettle();
    await tester.tap(find.text(Tk.clearAction));
    await tester.pumpAndSettle();
    expect(find.text(Tk.noRecords), findsOneWidget);
    expect(find.text(Tk.hoursMinutes(0, 25)), findsNWidgets(3));
    expect(find.text(Tk.recordCount(1)), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
