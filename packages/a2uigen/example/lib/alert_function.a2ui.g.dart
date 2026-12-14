// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format width=80

part of 'alert_function.dart';

// **************************************************************************
// A2uiGenPropsGenerator
// **************************************************************************

/// The generated contract of [AlertArgs]: one abstract getter per argument,
/// field-wise `==` / `hashCode` — `List` fields compare by identity,
/// matching freezed's documented behaviour. No copyWith: a function's
/// args arrive as a decoded raw map the body only reads.
mixin _$AlertArgs {
  String get text;

  @override
  bool operator ==(Object other) => other is _AlertArgs && other.text == text;

  @override
  int get hashCode => Object.hashAll(<Object?>[text]);

  @override
  String toString() => 'AlertArgs(text: $text)';
}

/// The generated concrete implementation of [AlertArgs] — the storage the
/// user class leaves to the part file (freezed's Concrete half).
class _AlertArgs implements AlertArgs {
  const _AlertArgs({required this.text});

  @override
  final String text;
}

final FunctionApi alertFunctionApi = FunctionApi(
  name: 'alert',
  argumentSchema: Schema.fromMap(<String, Object?>{
    'type': 'object',
    'properties': <String, Object?>{
      'text': <String, Object?>{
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
        'description': 'The text to show in the alert',
      },
    },
    'required': <Object?>['text'],
    'unevaluatedProperties': false,
  }),
  returnType: A2uiReturnType.void_,
  description: 'Shows the given text in a modal alert dialog. Requires a user activation, so call it from a component action such as a Button\'s onPress. This function has no return value.',
  requiresUserActivation: true,
);

AlertArgs alertArgsFrom(Map<String, Object?> raw, DataContext context) {
  final String? textDecoded = string.decode(
    A2uiCodec.unwrapDeep(raw['text']),
    A2uiFunctionCodecContext(key: 'text', args: raw, dataContext: context),
  );
  return _AlertArgs(text: textDecoded ?? '');
}

class $AlertFunction extends FunctionImplementation {
  static const FunctionSpec spec = FunctionSpec(
    'alert',
    <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'text': <String, Object?>{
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
          'description': 'The text to show in the alert',
        },
      },
      'required': <Object?>['text'],
      'unevaluatedProperties': false,
    },
    returnType: A2uiReturnType.void_,
    description: 'Shows the given text in a modal alert dialog. Requires a user activation, so call it from a component action such as a Button\'s onPress. This function has no return value.',
    requiresUserActivation: true,
  );

  $AlertFunction()
    : super(
        name: alertFunctionApi.name,
        argumentSchema: alertFunctionApi.argumentSchema,
        returnType: alertFunctionApi.returnType,
        description: alertFunctionApi.description,
        requiresUserActivation: alertFunctionApi.requiresUserActivation,
      );

  @override
  Object? execute(
    Map<String, dynamic> args,
    DataContext context, [
    CancellationSignal? cancellationSignal,
  ]) {
    AlertFunction.call(alertArgsFrom(args, context), context);
    return null;
  }
}
