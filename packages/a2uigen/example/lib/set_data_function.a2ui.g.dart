// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format width=80

part of 'set_data_function.dart';

// **************************************************************************
// A2uiGenPropsGenerator
// **************************************************************************

final FunctionApi setDataFunctionApi = FunctionApi(
  name: 'setData',
  argumentSchema: Schema.fromMap(<String, Object?>{
    'type': 'object',
    'properties': <String, Object?>{
      'path': <String, Object?>{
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
        'description': 'The data path to write, e.g. "/form/name"',
      },
      'value': <String, Object?>{
        'description': 'The value to store at the path',
      },
    },
    'required': <Object?>['path', 'value'],
    'unevaluatedProperties': false,
  }),
  returnType: A2uiReturnType.void_,
  description: 'Writes a value to a path in the surface data model. Every component bound to that path updates. Use it from a component action such as a Button\'s onPress to change what the surface shows. This function has no return value.',
);

class $SetDataFunction extends FunctionImplementation {
  static const FunctionSpec spec = FunctionSpec(
    'setData',
    <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'path': <String, Object?>{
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
          'description': 'The data path to write, e.g. "/form/name"',
        },
        'value': <String, Object?>{
          'description': 'The value to store at the path',
        },
      },
      'required': <Object?>['path', 'value'],
      'unevaluatedProperties': false,
    },
    returnType: A2uiFunctionReturn.void_(),
    description: 'Writes a value to a path in the surface data model. Every component bound to that path updates. Use it from a component action such as a Button\'s onPress to change what the surface shows. This function has no return value.',
  );

  $SetDataFunction()
    : super(
        name: setDataFunctionApi.name,
        argumentSchema: setDataFunctionApi.argumentSchema,
        returnType: setDataFunctionApi.returnType,
        description: setDataFunctionApi.description,
      );

  @override
  Object? execute(
    Map<String, dynamic> args,
    DataContext context, [
    CancellationSignal? cancellationSignal,
  ]) {
    final Map<String, Object?> raw = args.cast<String, Object?>();
    final String? pathDecoded = string.decode(
      A2uiCodec.unwrapDeep(raw['path']),
      A2uiFunctionCodecContext(key: 'path', args: raw, dataContext: context),
    );
    final Object? valueDecoded = any.decode(
      A2uiCodec.unwrapDeep(raw['value']),
      A2uiFunctionCodecContext(key: 'value', args: raw, dataContext: context),
    );
    SetDataFunction.call(
      path: pathDecoded ?? '',
      value: valueDecoded,
      context: context,
    );
    return null;
  }
}
