// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format width=80

part of 'timer_functions.dart';

// **************************************************************************
// A2uiGenPropsGenerator
// **************************************************************************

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
        'description': 'The timer name; its ticks write `/timers/<name>`',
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
        'description': 'The whole seconds to count down from; the timer stops at zero.\n\nOmit it for a stopwatch that counts up and runs until stopTimer.',
      },
    },
    'required': <Object?>['name'],
    'unevaluatedProperties': false,
  }),
  returnType: A2uiReturnType.void_,
  description: 'Starts a named timer. Each second it writes the remaining seconds to the data path "/timers/<name>" and their mm:ss clock to "/timers/<name>-clock", so bind a Text prop to those paths to show the countdown. Give "seconds" to count down from them and stop at zero; omit it for a stopwatch that counts up until stopTimer. Starting a running timer resets it. This function has no return value.',
);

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
          'description': 'The timer name; its ticks write `/timers/<name>`',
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
          'description': 'The whole seconds to count down from; the timer stops at zero.\n\nOmit it for a stopwatch that counts up and runs until stopTimer.',
        },
      },
      'required': <Object?>['name'],
      'unevaluatedProperties': false,
    },
    returnType: A2uiFunctionReturn.void_(),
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
    final Map<String, Object?> raw = args.cast<String, Object?>();
    final String? nameDecoded = string.decode(
      A2uiCodec.unwrapDeep(raw['name']),
      A2uiFunctionCodecContext(key: 'name', args: raw, dataContext: context),
    );
    final int? secondsDecoded = integer.decode(
      A2uiCodec.unwrapDeep(raw['seconds']),
      A2uiFunctionCodecContext(key: 'seconds', args: raw, dataContext: context),
    );
    StartTimerFunction.call(
      name: nameDecoded ?? '',
      seconds: secondsDecoded,
      context: context,
    );
    return null;
  }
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
    returnType: A2uiFunctionReturn.void_(),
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
    final Map<String, Object?> raw = args.cast<String, Object?>();
    final String? nameDecoded = string.decode(
      A2uiCodec.unwrapDeep(raw['name']),
      A2uiFunctionCodecContext(key: 'name', args: raw, dataContext: context),
    );
    StopTimerFunction.call(name: nameDecoded ?? '');
    return null;
  }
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
    returnType: A2uiFunctionReturn.string(),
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
    final Map<String, Object?> raw = args.cast<String, Object?>();
    final int? secondsDecoded = integer.decode(
      A2uiCodec.unwrapDeep(raw['seconds']),
      A2uiFunctionCodecContext(key: 'seconds', args: raw, dataContext: context),
    );
    return FormatTimeFunction.call(seconds: secondsDecoded ?? 0);
  }
}
