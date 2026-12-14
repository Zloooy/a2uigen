// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format width=80

part of 'timer_functions.dart';

// **************************************************************************
// A2uiGenPropsGenerator
// **************************************************************************

/// The generated contract of [StartTimerArgs]: one abstract getter per argument,
/// field-wise `==` / `hashCode` — `List` fields compare by identity,
/// matching freezed's documented behaviour. No copyWith: a function's
/// args arrive as a decoded raw map the body only reads.
mixin _$StartTimerArgs {
  String get name;
  int? get seconds;

  @override
  bool operator ==(Object other) =>
      other is _StartTimerArgs &&
      other.name == name &&
      other.seconds == seconds;

  @override
  int get hashCode => Object.hash(name, seconds);

  @override
  String toString() => 'StartTimerArgs(name: $name, seconds: $seconds)';
}

/// The generated concrete implementation of [StartTimerArgs] — the storage the
/// user class leaves to the part file (freezed's Concrete half).
class _StartTimerArgs implements StartTimerArgs {
  const _StartTimerArgs({required this.name, this.seconds});

  @override
  final String name;

  @override
  final int? seconds;
}

final FunctionApi startTimerFunctionApi = FunctionApi(
  name: 'startTimer',
  argumentSchema: Schema.fromMap(<String, Object?>{
    'type': 'object',
    'properties': <String, Object?>{
      'name': <String, Object?>{
        'oneOf': <Object?>[
          <String, Object?>{'type': 'string'},
          <String, Object?>{
            'type': 'object',
            'properties': <String, Object?>{
              '@path': <String, Object?>{'type': 'string'},
            },
            'required': <Object?>['@path'],
            'commonTypesRef': 'common_types.json#/\$defs/DataBinding',
          },
          <String, Object?>{
            'type': 'object',
            'properties': <String, Object?>{
              '@call': <String, Object?>{'type': 'string'},
            },
            'required': <Object?>['@call'],
            'commonTypesRef': 'common_types.json#/\$defs/FunctionCall',
          },
        ],
        'commonTypesRef': 'common_types.json#/\$defs/DynamicString',
        'description': 'The timer name; its ticks write /timers/<name>',
      },
      'seconds': <String, Object?>{
        'oneOf': <Object?>[
          <String, Object?>{'type': 'number'},
          <String, Object?>{
            'type': 'object',
            'properties': <String, Object?>{
              '@path': <String, Object?>{'type': 'string'},
            },
            'required': <Object?>['@path'],
            'commonTypesRef': 'common_types.json#/\$defs/DataBinding',
          },
          <String, Object?>{
            'type': 'object',
            'properties': <String, Object?>{
              '@call': <String, Object?>{'type': 'string'},
            },
            'required': <Object?>['@call'],
            'commonTypesRef': 'common_types.json#/\$defs/FunctionCall',
          },
        ],
        'commonTypesRef': 'common_types.json#/\$defs/DynamicNumber',
        'description': 'The whole seconds to count down from; the timer stops at zero. Omit it for a stopwatch that counts up and runs until stopTimer.',
      },
    },
    'required': <Object?>['name'],
    'unevaluatedProperties': false,
  }),
  returnType: A2uiReturnType.void_,
  description: 'Starts a named timer. Each second it writes the remaining seconds to the data path "/timers/<name>" and their mm:ss clock to "/timers/<name>-clock", so bind a Text prop to those paths to show the countdown. Give "seconds" to count down from them and stop at zero; omit it for a stopwatch that counts up until stopTimer. Starting a running timer resets it. This function has no return value.',
);

StartTimerArgs startTimerArgsFrom(
  Map<String, Object?> raw,
  DataContext context,
) {
  final String? nameDecoded = string.decode(
    A2uiCodec.unwrapDeep(raw['name']),
    A2uiFunctionCodecContext(key: 'name', args: raw, dataContext: context),
  );
  final int? secondsDecoded = integer.decode(
    A2uiCodec.unwrapDeep(raw['seconds']),
    A2uiFunctionCodecContext(key: 'seconds', args: raw, dataContext: context),
  );
  return _StartTimerArgs(name: nameDecoded ?? '', seconds: secondsDecoded);
}

class $StartTimerFunction extends FunctionImplementation {
  static const FunctionSpec spec = FunctionSpec(
    'startTimer',
    <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'name': <String, Object?>{
          'oneOf': <Object?>[
            <String, Object?>{'type': 'string'},
            <String, Object?>{
              'type': 'object',
              'properties': <String, Object?>{
                '@path': <String, Object?>{'type': 'string'},
              },
              'required': <Object?>['@path'],
              'commonTypesRef': 'common_types.json#/\$defs/DataBinding',
            },
            <String, Object?>{
              'type': 'object',
              'properties': <String, Object?>{
                '@call': <String, Object?>{'type': 'string'},
              },
              'required': <Object?>['@call'],
              'commonTypesRef': 'common_types.json#/\$defs/FunctionCall',
            },
          ],
          'commonTypesRef': 'common_types.json#/\$defs/DynamicString',
          'description': 'The timer name; its ticks write /timers/<name>',
        },
        'seconds': <String, Object?>{
          'oneOf': <Object?>[
            <String, Object?>{'type': 'number'},
            <String, Object?>{
              'type': 'object',
              'properties': <String, Object?>{
                '@path': <String, Object?>{'type': 'string'},
              },
              'required': <Object?>['@path'],
              'commonTypesRef': 'common_types.json#/\$defs/DataBinding',
            },
            <String, Object?>{
              'type': 'object',
              'properties': <String, Object?>{
                '@call': <String, Object?>{'type': 'string'},
              },
              'required': <Object?>['@call'],
              'commonTypesRef': 'common_types.json#/\$defs/FunctionCall',
            },
          ],
          'commonTypesRef': 'common_types.json#/\$defs/DynamicNumber',
          'description': 'The whole seconds to count down from; the timer stops at zero. Omit it for a stopwatch that counts up and runs until stopTimer.',
        },
      },
      'required': <Object?>['name'],
      'unevaluatedProperties': false,
    },
    returnType: A2uiReturnType.void_,
    description: 'Starts a named timer. Each second it writes the remaining seconds to the data path "/timers/<name>" and their mm:ss clock to "/timers/<name>-clock", so bind a Text prop to those paths to show the countdown. Give "seconds" to count down from them and stop at zero; omit it for a stopwatch that counts up until stopTimer. Starting a running timer resets it. This function has no return value.',
  );

  $StartTimerFunction()
    : super(
        name: startTimerFunctionApi.name,
        argumentSchema: startTimerFunctionApi.argumentSchema,
        returnType: startTimerFunctionApi.returnType,
        description: startTimerFunctionApi.description,
      );

  @override
  Object? execute(
    Map<String, dynamic> args,
    DataContext context, [
    CancellationSignal? cancellationSignal,
  ]) {
    StartTimerFunction.call(startTimerArgsFrom(args, context), context);
    return null;
  }
}

/// The generated contract of [StopTimerArgs]: one abstract getter per argument,
/// field-wise `==` / `hashCode` — `List` fields compare by identity,
/// matching freezed's documented behaviour. No copyWith: a function's
/// args arrive as a decoded raw map the body only reads.
mixin _$StopTimerArgs {
  String get name;

  @override
  bool operator ==(Object other) =>
      other is _StopTimerArgs && other.name == name;

  @override
  int get hashCode => Object.hashAll(<Object?>[name]);

  @override
  String toString() => 'StopTimerArgs(name: $name)';
}

/// The generated concrete implementation of [StopTimerArgs] — the storage the
/// user class leaves to the part file (freezed's Concrete half).
class _StopTimerArgs implements StopTimerArgs {
  const _StopTimerArgs({required this.name});

  @override
  final String name;
}

final FunctionApi stopTimerFunctionApi = FunctionApi(
  name: 'stopTimer',
  argumentSchema: Schema.fromMap(<String, Object?>{
    'type': 'object',
    'properties': <String, Object?>{
      'name': <String, Object?>{
        'oneOf': <Object?>[
          <String, Object?>{'type': 'string'},
          <String, Object?>{
            'type': 'object',
            'properties': <String, Object?>{
              '@path': <String, Object?>{'type': 'string'},
            },
            'required': <Object?>['@path'],
            'commonTypesRef': 'common_types.json#/\$defs/DataBinding',
          },
          <String, Object?>{
            'type': 'object',
            'properties': <String, Object?>{
              '@call': <String, Object?>{'type': 'string'},
            },
            'required': <Object?>['@call'],
            'commonTypesRef': 'common_types.json#/\$defs/FunctionCall',
          },
        ],
        'commonTypesRef': 'common_types.json#/\$defs/DynamicString',
        'description': 'The timer name to stop',
      },
    },
    'required': <Object?>['name'],
    'unevaluatedProperties': false,
  }),
  returnType: A2uiReturnType.void_,
  description: 'Stops the named timer started by startTimer. The last value stays at "/timers/<name>". This function has no return value.',
);

StopTimerArgs stopTimerArgsFrom(Map<String, Object?> raw, DataContext context) {
  final String? nameDecoded = string.decode(
    A2uiCodec.unwrapDeep(raw['name']),
    A2uiFunctionCodecContext(key: 'name', args: raw, dataContext: context),
  );
  return _StopTimerArgs(name: nameDecoded ?? '');
}

class $StopTimerFunction extends FunctionImplementation {
  static const FunctionSpec spec = FunctionSpec(
    'stopTimer',
    <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'name': <String, Object?>{
          'oneOf': <Object?>[
            <String, Object?>{'type': 'string'},
            <String, Object?>{
              'type': 'object',
              'properties': <String, Object?>{
                '@path': <String, Object?>{'type': 'string'},
              },
              'required': <Object?>['@path'],
              'commonTypesRef': 'common_types.json#/\$defs/DataBinding',
            },
            <String, Object?>{
              'type': 'object',
              'properties': <String, Object?>{
                '@call': <String, Object?>{'type': 'string'},
              },
              'required': <Object?>['@call'],
              'commonTypesRef': 'common_types.json#/\$defs/FunctionCall',
            },
          ],
          'commonTypesRef': 'common_types.json#/\$defs/DynamicString',
          'description': 'The timer name to stop',
        },
      },
      'required': <Object?>['name'],
      'unevaluatedProperties': false,
    },
    returnType: A2uiReturnType.void_,
    description: 'Stops the named timer started by startTimer. The last value stays at "/timers/<name>". This function has no return value.',
  );

  $StopTimerFunction()
    : super(
        name: stopTimerFunctionApi.name,
        argumentSchema: stopTimerFunctionApi.argumentSchema,
        returnType: stopTimerFunctionApi.returnType,
        description: stopTimerFunctionApi.description,
      );

  @override
  Object? execute(
    Map<String, dynamic> args,
    DataContext context, [
    CancellationSignal? cancellationSignal,
  ]) {
    StopTimerFunction.call(stopTimerArgsFrom(args, context), context);
    return null;
  }
}

/// The generated contract of [FormatTimeArgs]: one abstract getter per argument,
/// field-wise `==` / `hashCode` — `List` fields compare by identity,
/// matching freezed's documented behaviour. No copyWith: a function's
/// args arrive as a decoded raw map the body only reads.
mixin _$FormatTimeArgs {
  int get seconds;

  @override
  bool operator ==(Object other) =>
      other is _FormatTimeArgs && other.seconds == seconds;

  @override
  int get hashCode => Object.hashAll(<Object?>[seconds]);

  @override
  String toString() => 'FormatTimeArgs(seconds: $seconds)';
}

/// The generated concrete implementation of [FormatTimeArgs] — the storage the
/// user class leaves to the part file (freezed's Concrete half).
class _FormatTimeArgs implements FormatTimeArgs {
  const _FormatTimeArgs({required this.seconds});

  @override
  final int seconds;
}

final FunctionApi formatTimeFunctionApi = FunctionApi(
  name: 'formatTime',
  argumentSchema: Schema.fromMap(<String, Object?>{
    'type': 'object',
    'properties': <String, Object?>{
      'seconds': <String, Object?>{
        'oneOf': <Object?>[
          <String, Object?>{'type': 'number'},
          <String, Object?>{
            'type': 'object',
            'properties': <String, Object?>{
              '@path': <String, Object?>{'type': 'string'},
            },
            'required': <Object?>['@path'],
            'commonTypesRef': 'common_types.json#/\$defs/DataBinding',
          },
          <String, Object?>{
            'type': 'object',
            'properties': <String, Object?>{
              '@call': <String, Object?>{'type': 'string'},
            },
            'required': <Object?>['@call'],
            'commonTypesRef': 'common_types.json#/\$defs/FunctionCall',
          },
        ],
        'commonTypesRef': 'common_types.json#/\$defs/DynamicNumber',
        'description': 'The whole seconds to format, e.g. the data path a timer ticks into',
      },
    },
    'required': <Object?>['seconds'],
    'unevaluatedProperties': false,
  }),
  returnType: A2uiReturnType.string,
  description: 'Formats a whole number of seconds as an mm:ss clock, e.g. 65 gives "01:05". Pass the seconds a timer ticks into "/timers/<name>" to show a clock. This function returns a string.',
);

FormatTimeArgs formatTimeArgsFrom(
  Map<String, Object?> raw,
  DataContext context,
) {
  final int? secondsDecoded = integer.decode(
    A2uiCodec.unwrapDeep(raw['seconds']),
    A2uiFunctionCodecContext(key: 'seconds', args: raw, dataContext: context),
  );
  return _FormatTimeArgs(seconds: secondsDecoded ?? 0);
}

class $FormatTimeFunction extends FunctionImplementation {
  static const FunctionSpec spec = FunctionSpec(
    'formatTime',
    <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'seconds': <String, Object?>{
          'oneOf': <Object?>[
            <String, Object?>{'type': 'number'},
            <String, Object?>{
              'type': 'object',
              'properties': <String, Object?>{
                '@path': <String, Object?>{'type': 'string'},
              },
              'required': <Object?>['@path'],
              'commonTypesRef': 'common_types.json#/\$defs/DataBinding',
            },
            <String, Object?>{
              'type': 'object',
              'properties': <String, Object?>{
                '@call': <String, Object?>{'type': 'string'},
              },
              'required': <Object?>['@call'],
              'commonTypesRef': 'common_types.json#/\$defs/FunctionCall',
            },
          ],
          'commonTypesRef': 'common_types.json#/\$defs/DynamicNumber',
          'description': 'The whole seconds to format, e.g. the data path a timer ticks into',
        },
      },
      'required': <Object?>['seconds'],
      'unevaluatedProperties': false,
    },
    returnType: A2uiReturnType.string,
    description: 'Formats a whole number of seconds as an mm:ss clock, e.g. 65 gives "01:05". Pass the seconds a timer ticks into "/timers/<name>" to show a clock. This function returns a string.',
  );

  $FormatTimeFunction()
    : super(
        name: formatTimeFunctionApi.name,
        argumentSchema: formatTimeFunctionApi.argumentSchema,
        returnType: formatTimeFunctionApi.returnType,
        description: formatTimeFunctionApi.description,
      );

  @override
  Object? execute(
    Map<String, dynamic> args,
    DataContext context, [
    CancellationSignal? cancellationSignal,
  ]) {
    return FormatTimeFunction.call(formatTimeArgsFrom(args, context), context);
  }
}
