// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format width=80

part of 'alert_function.dart';

// **************************************************************************
// A2uiGenPropsGenerator
// **************************************************************************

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
    returnType: A2uiFunctionReturn.void_(),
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
    final Map<String, Object?> raw = args.cast<String, Object?>();
    final String? textDecoded = string.decode(
      A2uiCodec.unwrapDeep(raw['text']),
      A2uiFunctionCodecContext(key: 'text', args: raw, dataContext: context),
    );
    AlertFunction.call(text: textDecoded ?? '');
    return null;
  }
}
