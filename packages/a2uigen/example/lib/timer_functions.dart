import 'dart:async';

import 'package:a2uigen_annotation/a2uigen_annotation.dart';
import 'package:a2ui_core/a2ui_core.dart';
import 'package:json_schema_builder/json_schema_builder.dart';

part 'timer_functions.a2ui.g.dart';

/// The data path the timer named [name] shows: its remaining whole seconds
/// while a countdown runs, and its formatted `mm:ss` clock next to them.
({String seconds, String clock}) timerPaths(String name) =>
    (seconds: '/timers/$name', clock: '/timers/$name-clock');

/// Formats [totalSeconds] as `mm:ss` (`05:09`, `60:00`, `00:00`): the shape
/// [formatTime] renders and the countdown writes beside its raw seconds.
String formatClock(int totalSeconds) {
  final int clamped = totalSeconds < 0 ? 0 : totalSeconds;
  final String minutes = (clamped ~/ 60).toString().padLeft(2, '0');
  final String seconds = (clamped % 60).toString().padLeft(2, '0');
  return '$minutes:$seconds';
}

/// The app's running timers: the `startTimer`/`stopTimer` pair's shared
/// registry, keyed by the timer name the agent picks. A timer is a [Timer]
/// that ticks every second and writes its state into the data model at its
/// own paths ([timerPaths]), so any component bound to those paths re-renders
/// with each tick.
final Map<String, Timer> appTimers = <String, Timer>{};

/// Writes the tick (or reset) values for the timer named [name] into
/// [context]'s data model: the whole seconds at `/timers/<name>` and their
/// `mm:ss` clock at `/timers/<name>-clock`.
void writeTimerTick(DataContext context, String name, int seconds) {
  final ({String seconds, String clock}) paths = timerPaths(name);
  context.dataModel.set(paths.seconds, seconds);
  context.dataModel.set(paths.clock, formatClock(seconds));
}

/// The `startTimer` function's arguments.
@A2uiGenProps()
abstract class StartTimerArgs({
  @A2uiGenProp(description: 'The timer name; its ticks write /timers/<name>')
  @override
  required final String name,
  @A2uiGenProp(
    description:
        'The whole seconds to count down from; the timer stops at zero. '
        'Omit it for a stopwatch that counts up and runs until stopTimer.',
  )
  @override
  final int? seconds,
}) with _$StartTimerArgs;

/// The `startTimer` function's implementation: starts (or restarts) the named
/// timer at zero and ticks it every second into the data model.
///
/// With `seconds`, the timer counts down from them and stops itself at zero;
/// without, it counts up until [StopTimerFunction] stops it. Re-starting a
/// running timer resets it. The body returns nothing; see [appTimers] for
/// where the live timers live.
@A2uiGenFunction(
  'startTimer',
  returnType: A2uiReturnType.void_,
  description:
      'Starts a named timer. Each second it writes the remaining seconds to '
      'the data path "/timers/<name>" and their mm:ss clock to '
      '"/timers/<name>-clock", so bind a Text prop to those paths to show the '
      'countdown. Give "seconds" to count down from them and stop at zero; '
      'omit it for a stopwatch that counts up until stopTimer. Starting a '
      'running timer resets it. This function has no return value.',
)
class StartTimerFunction extends $StartTimerFunction {
  StartTimerFunction();

  /// The catalog entry carrier this class inherits from
  /// `$StartTimerFunction` (`static const FunctionSpec spec`), re-declared
  /// so the `@A2uiGenCatalog(functions: [StartTimerFunction.spec])` entry names
  /// this class.
  static const FunctionSpec spec = $StartTimerFunction.spec;

  static void call(StartTimerArgs args, DataContext context) {
    appTimers.remove(args.name)?.cancel();
    final int? from = args.seconds;
    if (from == null) {
      // Stopwatch: count up from zero until stopTimer stops it.
      writeTimerTick(context, args.name, 0);
      appTimers[args.name] = Timer.periodic(
        const Duration(seconds: 1),
        (Timer timer) => writeTimerTick(context, args.name, timer.tick - 1),
      );
      return;
    }
    // Countdown: show the full duration, then tick down and stop at zero.
    final int start = from < 0 ? 0 : from;
    writeTimerTick(context, args.name, start);
    if (start == 0) return;
    appTimers[args.name] = Timer.periodic(const Duration(seconds: 1), (
      Timer timer,
    ) {
      final int remaining = start - timer.tick;
      writeTimerTick(context, args.name, remaining < 0 ? 0 : remaining);
      if (remaining <= 0) {
        timer.cancel();
        appTimers.remove(args.name);
      }
    });
  }
}

/// The `stopTimer` function's arguments.
@A2uiGenProps()
abstract class StopTimerArgs({
  @A2uiGenProp(description: 'The timer name to stop')
  @override
  required final String name,
}) with _$StopTimerArgs;

/// The `stopTimer` function's implementation: cancels the named timer,
/// leaving its last value in the data model (so the surface keeps showing
/// where it stopped). A countdown that reached zero has already stopped
/// itself; calling this for it is harmless.
@A2uiGenFunction(
  'stopTimer',
  returnType: A2uiReturnType.void_,
  description:
      'Stops the named timer started by startTimer. The last value stays at '
      '"/timers/<name>". This function has no return value.',
)
class StopTimerFunction extends $StopTimerFunction {
  StopTimerFunction();

  /// The catalog entry carrier this class inherits from
  /// `$StopTimerFunction` (`static const FunctionSpec spec`), re-declared
  /// so the `@A2uiGenCatalog(functions: [StopTimerFunction.spec])` entry names
  /// this class.
  static const FunctionSpec spec = $StopTimerFunction.spec;

  static void call(StopTimerArgs args, DataContext context) {
    appTimers.remove(args.name)?.cancel();
  }
}

/// The `formatTime` function's arguments.
@A2uiGenProps()
abstract class FormatTimeArgs({
  @A2uiGenProp(
    description:
        'The whole seconds to format, e.g. the data path a timer ticks into',
  )
  @override
  required final int seconds,
}) with _$FormatTimeArgs;

/// The `formatTime` function's implementation: renders [FormatTimeArgs.seconds]
/// as an `mm:ss` clock (`65` → `"01:05"`, negatives clamp to `"00:00"`).
///
/// A pure value function: it reads its argument resolved from the data model,
/// so a Text bound to `{"@call": "formatTime", "args": {"seconds":
/// {"@path": "/timers/quiz"}}}` re-renders on every tick.
@A2uiGenFunction(
  'formatTime',
  returnType: A2uiReturnType.string,
  description:
      'Formats a whole number of seconds as an mm:ss clock, e.g. 65 gives '
      '"01:05". Pass the seconds a timer ticks into "/timers/<name>" to show '
      'a clock. This function returns a string.',
)
class FormatTimeFunction extends $FormatTimeFunction {
  FormatTimeFunction();

  /// The catalog entry carrier this class inherits from
  /// `$FormatTimeFunction` (`static const FunctionSpec spec`), re-declared
  /// so the `@A2uiGenCatalog(functions: [FormatTimeFunction.spec])` entry names
  /// this class.
  static const FunctionSpec spec = $FormatTimeFunction.spec;

  static String call(FormatTimeArgs args, DataContext context) =>
      formatClock(args.seconds);
}
