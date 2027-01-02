import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../glass/tingke_glass.dart';
import '../l10n/tingke_strings.dart';
import 'focus_timer.dart';
import 'focus_history_calendar_widget.dart';

class TingkeTimerPage extends ConsumerWidget {
  const TingkeTimerPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 只订阅影响页面骨架的字段：计时中每 200ms 的剩余时间变化只刷新 _TimerCard，
    // 不再重建统计卡片、日历与记录列表。
    final summary = ref.watch(
      focusTimerProvider.select(
        (t) => (
          t.mode,
          t.initialized,
          t.isRunning,
          t.hasProgress,
          t.error,
          t.history,
        ),
      ),
    );
    final (mode, initialized, isRunning, hasProgress, error, history) = summary;
    final notifier = ref.read(focusTimerProvider.notifier);
    final cs = Theme.of(context).colorScheme;
    final canSwitch = initialized && !isRunning && !hasProgress;

    return ListView(
      // 32 是原有留白；MediaQuery.padding.bottom 里带着悬浮 chrome 的高度
      // （Scaffold extendBody），否则最后一张卡片会被玻璃导航挡掉。
      padding: EdgeInsets.fromLTRB(
        16,
        16,
        16,
        32 + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        Text(Tk.timerTitle, style: _headlineStyle(context)),
        const SizedBox(height: 16),
        SegmentedButton<FocusTimerMode>(
          segments: const [
            ButtonSegment(
              value: FocusTimerMode.pomodoro,
              icon: Icon(Icons.timer_outlined),
              label: Text(Tk.modePomodoro),
            ),
            ButtonSegment(
              value: FocusTimerMode.stopwatch,
              icon: Icon(Icons.all_inclusive),
              label: Text(Tk.modeStopwatch),
            ),
          ],
          selected: {mode},
          onSelectionChanged: canSwitch
              ? (selection) {
                  if (selection.isNotEmpty) {
                    unawaited(notifier.setMode(selection.first));
                  }
                }
              : null,
        ),
        if (!canSwitch && (isRunning || hasProgress))
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              Tk.timerSwitchHint,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: cs.onSurfaceVariant),
            ),
          ),
        const SizedBox(height: 14),
        if (error != null) ...[
          _ErrorBanner(message: error),
          const SizedBox(height: 12),
        ],
        const _TimerCard(),
        const SizedBox(height: 16),
        _SummaryRow(history: history),
        const SizedBox(height: 16),
        // 累计专注统计卡片
        TingkeGlassPanel(
          padding: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.calendar_month_rounded,
                      color: cs.primary,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        Tk.focusStats,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                FocusHistoryCalendarWidget(history: history),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              child: Text(
                Tk.recentRecords,
                style: Theme.of(context).textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            if (history.sessions.isNotEmpty)
              TextButton.icon(
                onPressed: () => _confirmClear(context, notifier),
                icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                label: const Text(Tk.clearRecords),
              ),
          ],
        ),
        const SizedBox(height: 6),
        if (!initialized)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 28),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (history.sessions.isEmpty)
          TingkeGlassPanel(
            padding: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.hourglass_empty, color: cs.onSurfaceVariant),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      Tk.noRecords,
                      style: TextStyle(color: cs.onSurfaceVariant, height: 1.5),
                    ),
                  ),
                ],
              ),
            ),
          )
        else
          TingkeGlassPanel(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < history.sessions.length && i < 12; i++) ...[
                  if (i > 0) const Divider(height: 1, indent: 64),
                  _SessionTile(session: history.sessions[i]),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Future<void> _confirmClear(
    BuildContext context,
    FocusTimerNotifier notifier,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text(Tk.clearConfirmTitle),
        content: const Text(Tk.clearConfirmBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text(Tk.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text(Tk.clearAction),
          ),
        ],
      ),
    );
    if (confirmed == true && context.mounted) {
      await notifier.clearSessions();
    }
  }
}

class _TimerCard extends ConsumerWidget {
  const _TimerCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final timer = ref.watch(focusTimerProvider);
    final notifier = ref.read(focusTimerProvider.notifier);
    final cs = Theme.of(context).colorScheme;
    final isBreak = timer.isBreak;
    final accent = isBreak ? cs.tertiary : cs.primary;
    final phaseLabel = switch (timer.phase) {
      PomodoroPhase.focus => Tk.phaseFocus,
      PomodoroPhase.shortBreak => Tk.phaseShortBreak,
      PomodoroPhase.longBreak => Tk.phaseLongBreak,
    };
    final shown = timer.mode == FocusTimerMode.stopwatch
        ? timer.elapsed
        : timer.remaining;
    final ringValue = timer.mode == FocusTimerMode.stopwatch
        ? (timer.elapsed.inMilliseconds % 60000) / 60000
        : timer.progress;
    final primaryLabel = timer.isRunning
        ? Tk.timerPause
        : (timer.hasProgress ? Tk.timerResume : Tk.timerStart);
    final canEnd =
        timer.initialized &&
        (timer.isRunning ||
            timer.hasProgress ||
            (timer.mode == FocusTimerMode.pomodoro && isBreak));

    return TingkeGlassPanel(
      padding: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 22, 16, 20),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  isBreak ? Icons.coffee_outlined : Icons.center_focus_strong,
                  color: accent,
                  size: 20,
                ),
                const SizedBox(width: 6),
                Text(
                  timer.mode == FocusTimerMode.stopwatch
                      ? Tk.modeStopwatch
                      : phaseLabel,
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(color: accent, fontWeight: FontWeight.w700),
                ),
              ],
            ),
            const SizedBox(height: 18),
            // 圆环与时间每 200ms 更新一次，独立成层避免带动整张玻璃面板重绘。
            RepaintBoundary(
              child: SizedBox.square(
              dimension: 244,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  CircularProgressIndicator(
                    value: ringValue.clamp(0.0, 1.0),
                    strokeWidth: 10,
                    strokeCap: StrokeCap.round,
                    color: accent,
                    backgroundColor: accent.withValues(alpha: 0.13),
                  ),
                  Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          timer.mode == FocusTimerMode.pomodoro
                              ? phaseLabel
                              : Tk.modeStopwatch,
                          style: themeSmallLabel(context),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _formatClock(shown),
                          style: Theme.of(context).textTheme.displayMedium
                              ?.copyWith(
                                fontWeight: FontWeight.w700,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                                letterSpacing: -0.5,
                              ),
                        ),
                        if (timer.isRunning) ...[
                          const SizedBox(height: 2),
                          Text(
                            Tk.timerRunning,
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(color: cs.onSurfaceVariant),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
            ),
            if (timer.mode == FocusTimerMode.pomodoro) ...[
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    Tk.cycleProgress,
                    style: Theme.of(context).textTheme.labelMedium
                        ?.copyWith(color: cs.onSurfaceVariant),
                  ),
                  const SizedBox(width: 10),
                  for (var i = 0; i < FocusTimerState.focusesPerLongBreak; i++)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: i < timer.completedInCycle
                              ? cs.primary
                              : cs.outlineVariant.withValues(alpha: 0.7),
                        ),
                      ),
                    ),
                  const SizedBox(width: 8),
                  Text(
                    Tk.cycleHint(timer.completedInCycle),
                    style: Theme.of(context).textTheme.labelSmall
                        ?.copyWith(color: cs.onSurfaceVariant),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(
                timer.mode == FocusTimerMode.stopwatch
                    ? Tk.timerStopwatchHint
                    : Tk.timerPomodoroHint,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: cs.onSurfaceVariant, height: 1.45),
              ),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                if (canEnd) ...[
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => unawaited(notifier.finishCurrent()),
                      icon: Icon(
                        isBreak
                            ? Icons.skip_next_outlined
                            : Icons.stop_circle_outlined,
                      ),
                      label: Text(isBreak ? Tk.timerSkipBreak : Tk.timerFinish),
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  flex: canEnd ? 1 : 2,
                  child: FilledButton.icon(
                    onPressed: timer.initialized
                        ? () {
                            if (timer.isRunning) {
                              unawaited(notifier.pause());
                            } else {
                              unawaited(notifier.start());
                            }
                          }
                        : null,
                    icon: Icon(
                      timer.isRunning
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                    ),
                    label: Text(primaryLabel),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SummaryRow extends StatefulWidget {
  const _SummaryRow({required this.history});

  final FocusHistory history;

  @override
  State<_SummaryRow> createState() => _SummaryRowState();
}

class _SummaryRowState extends State<_SummaryRow> with WidgetsBindingObserver {
  Timer? _dayRollover;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scheduleDayRollover();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshDay();
  }

  void _refreshDay() {
    setState(() {});
    _scheduleDayRollover();
  }

  void _scheduleDayRollover() {
    _dayRollover?.cancel();
    final now = DateTime.now();
    final midnight = DateTime(now.year, now.month, now.day + 1);
    _dayRollover = Timer(midnight.difference(now), _refreshDay);
  }

  @override
  void dispose() {
    _dayRollover?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final history = widget.history;
    return Row(
      children: [
        Expanded(
          child: _StatCard(
            label: Tk.todayFocus,
            value: _humanMinutes(history.secondsOn(DateTime.now()) ~/ 60),
            icon: Icons.today_outlined,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _StatCard(
            label: Tk.totalFocus,
            value: _humanMinutes(history.totalSeconds ~/ 60),
            icon: Icons.auto_graph_rounded,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _StatCard(
            label: Tk.focusTimes,
            value: Tk.recordCount(history.completedCount),
            icon: Icons.local_fire_department_outlined,
          ),
        ),
      ],
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.label,
    required this.value,
    required this.icon,
  });

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return TingkeGlassPanel(
      padding: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
        child: Column(
          children: [
            Icon(icon, size: 20, color: cs.primary),
            const SizedBox(height: 8),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleSmall
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall
                  ?.copyWith(color: cs.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

class _SessionTile extends StatelessWidget {
  const _SessionTile({required this.session});

  final FocusSession session;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final pomodoro = session.mode == FocusTimerMode.pomodoro;
    final status = session.completed
        ? Tk.sessionCompleted
        : Tk.sessionEndedEarly;
    return ListTile(
      leading: CircleAvatar(
        backgroundColor: (pomodoro ? cs.primaryContainer : cs.tertiaryContainer)
            .withValues(alpha: 0.7),
        child: Icon(
          pomodoro ? Icons.timer_outlined : Icons.all_inclusive,
          color: pomodoro ? cs.onPrimaryContainer : cs.onTertiaryContainer,
          size: 20,
        ),
      ),
      title: Text(pomodoro ? Tk.sessionPomodoro : Tk.sessionStopwatch),
      subtitle: Text('${_formatDateTime(session.startedAt)} · $status'),
      trailing: Text(
        _formatClock(Duration(seconds: session.durationSeconds)),
        style: Theme.of(context).textTheme.titleSmall?.copyWith(
          fontWeight: FontWeight.w700,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cs.errorContainer.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline, color: cs.onErrorContainer, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(message, style: TextStyle(color: cs.onErrorContainer)),
          ),
        ],
      ),
    );
  }
}

TextStyle? _headlineStyle(BuildContext context) =>
    Theme.of(context).textTheme.headlineMedium
        ?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.4);

TextStyle themeSmallLabel(BuildContext context) =>
    Theme.of(context).textTheme.labelMedium?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      letterSpacing: 1.2,
    ) ??
    const TextStyle(fontSize: 12);

String _formatClock(Duration value) {
  final totalSeconds = value.inSeconds < 0 ? 0 : value.inSeconds;
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  final mm = minutes.toString().padLeft(2, '0');
  final ss = seconds.toString().padLeft(2, '0');
  return hours > 0 ? '${hours.toString().padLeft(2, '0')}:$mm:$ss' : '$mm:$ss';
}

String _humanMinutes(int minutes) {
  final hours = minutes ~/ 60;
  final rest = minutes % 60;
  if (minutes == 0) return Tk.hoursMinutes(0, 0);
  return Tk.hoursMinutes(hours, rest);
}

String _formatDateTime(DateTime value) {
  final local = value.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(local.month)}-${two(local.day)} ${two(local.hour)}:${two(local.minute)}';
}
