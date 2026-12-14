// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format width=80

part of 'set_data_function.dart';

// **************************************************************************
// A2uiGenPropsGenerator
// **************************************************************************

/// The generated contract of [SetDataArgs]: one abstract getter per argument,
/// field-wise `==` / `hashCode` — `List` fields compare by identity,
/// matching freezed's documented behaviour. No copyWith: a function's
/// args arrive as a decoded raw map the body only reads.
mixin _$SetDataArgs {
  String get path;
  Object? get value;

  @override
  bool operator ==(Object other) =>
      other is _SetDataArgs && other.path == path && other.value == value;

  @override
  int get hashCode => Object.hash(path, value);

  @override
  String toString() => 'SetDataArgs(path: $path, value: $value)';
}

/// The generated concrete implementation of [SetDataArgs] — the storage the
/// user class leaves to the part file (freezed's Concrete half).
class _SetDataArgs implements SetDataArgs {
  const _SetDataArgs({required this.path, required this.value});

  @override
  final String path;

  @override
  final Object? value;
}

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

SetDataArgs setDataArgsFrom(Map<String, Object?> raw, DataContext context) {
  final String? pathDecoded = string.decode(
    A2uiCodec.unwrapDeep(raw['path']),
    A2uiFunctionCodecContext(key: 'path', args: raw, dataContext: context),
  );
  final Object? valueDecoded = any.decode(
    A2uiCodec.unwrapDeep(raw['value']),
    A2uiFunctionCodecContext(key: 'value', args: raw, dataContext: context),
  );
  return _SetDataArgs(path: pathDecoded ?? '', value: valueDecoded);
}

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
    returnType: A2uiReturnType.void_,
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
    SetDataFunction.call(setDataArgsFrom(args, context), context);
    return null;
  }
}
