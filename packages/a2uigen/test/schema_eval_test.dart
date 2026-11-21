/// Unit tests for `SchemaEvaluator` (lib/src/schema_eval.dart), driven from one
/// synthetic library with name-matched `Schema` / `ComponentApi` /
/// `CommonSchemasV1` stand-ins resolved via [AnalysisContextCollection].
library;

import 'dart:io' as io;

import 'package:a2uigen/src/element_reader.dart';
import 'package:a2uigen/src/schema_eval.dart';
import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/file_system/physical_file_system.dart';
import 'package:flutter_test/flutter_test.dart';

/// The `commonTypesRef` marker as `a2ui_core`'s `_withRef` writes it.
Map<String, Object?> ref(String name) => <String, Object?>{
  'commonTypesRef': 'common_types.json#/\$defs/$name',
};

/// The `DataBinding` member of a Dynamic* union (mirrors `commonSchemaFallback`).
Map<String, Object?> binding() => <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    '@path': <String, Object?>{'type': 'string'},
  },
  'required': <Object?>['@path'],
  ...ref('DataBinding'),
};

/// The `FunctionCall` member of a Dynamic* union (mirrors `commonSchemaFallback`).
Map<String, Object?> call() => <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    '@call': <String, Object?>{'type': 'string'},
  },
  'required': <Object?>['@call'],
  ...ref('FunctionCall'),
};

/// The `CommonSchemasV1.dynamicStringList` shape (the Table's `columns`).
Map<String, Object?> dynamicStringList() => <String, Object?>{
  'oneOf': <Object?>[
    <String, Object?>{
      'type': 'array',
      'items': <String, Object?>{'type': 'string'},
    },
    binding(),
    call(),
  ],
  ...ref('DynamicStringList'),
};

/// The synthetic referencing library, resolved once for the whole file. The
/// stand-ins reproduce the shapes `SchemaEvaluator` matches by name.
const String _kSource = '''
extension type Schema(Map<String, Object?> map) {
  const Schema.fromMap(Map<String, Object?> m) : map = m;
  static Schema object({
    Map<String, Object?>? properties,
    List<String>? required,
  }) =>
      Schema.fromMap(<String, Object?>{});
  static Schema combined({List<Schema>? oneOf, List<Schema>? anyOf}) =>
      Schema.fromMap(<String, Object?>{});
  static Schema list({Schema? items}) => Schema.fromMap(<String, Object?>{});
  static Schema string() => Schema.fromMap(<String, Object?>{});
}

class ComponentApi {
  final String name;
  final Schema schema;
  final List<String>? allowedParents;
  final List<String>? allowedChildren;
  const ComponentApi({
    required this.name,
    required this.schema,
    this.allowedParents,
    this.allowedChildren,
  });
}

Map<String, Object?> _withRef(Schema schema, String name) =>
    <String, Object?>{};

class CommonSchemasV1 {
  static final Schema dynamicStringList = Schema.combined(
    oneOf: <Schema>[
      Schema.list(items: Schema.string()),
      _withRef(Schema.object(), 'DataBinding'),
      _withRef(Schema.object(), 'FunctionCall'),
    ],
  );
}

const Map<String, Object?> mp = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{'a': <String, Object?>{'type': 'string'}},
};

final Schema fromMapSchema = Schema.fromMap(mp);
final Schema inlineSchema = Schema.fromMap(<String, Object?>{'type': 'string'});
final ComponentApi api = ComponentApi(name: 'Table', schema: fromMapSchema);
final ComponentApi leafApi = ComponentApi(
  name: 'Table',
  schema: fromMapSchema,
  allowedChildren: <String>[],
);
final ComponentApi constrainedApi = ComponentApi(
  name: 'Header',
  schema: fromMapSchema,
  allowedParents: <String>['Column'],
  allowedChildren: <String>['Cell'],
);
final Schema refSchema = inlineSchema;
final Schema objectSchema = Schema.object(
  properties: <String, Object?>{
    'a': <String, Object?>{'type': 'string'},
    'b': <String, Object?>{'type': 'number'},
  },
  required: <String>['a'],
);
final Schema combinedSchema = Schema.combined(
  oneOf: <Schema>[
    Schema.fromMap(<String, Object?>{'type': 'string'}),
    Schema.fromMap(<String, Object?>{'type': 'number'}),
  ],
);
final Schema commonSchema = CommonSchemasV1.dynamicStringList;
Object? unknownFunction(int a, int b) => null;
final unsupported = unknownFunction(1, 2);
''';

/// Resolves [_kSource] and returns the [ResolvedLibraryResult] (element model +
/// parsed AST). Written to a temp dir: the analysis context reads the physical
/// file system, and the SDK comes from real disk.
Future<ResolvedLibraryResult> _resolveSyntheticLibrary() async {
  final io.Directory temp = io.Directory.systemTemp.createTempSync(
    'a2ui_schema_eval_',
  );
  addTearDown(() => temp.deleteSync(recursive: true));
  final io.File source = io.File('${temp.path}/synthetic.dart');
  source.writeAsStringSync(_kSource);
  final String diskPath = source.path;

  final AnalysisContextCollection collection = AnalysisContextCollection(
    includedPaths: <String>[diskPath],
    resourceProvider: PhysicalResourceProvider.INSTANCE,
    sdkPath: _dartSdkPath(),
  );
  final SomeResolvedLibraryResult result = await collection
      .contexts
      .single
      .currentSession
      .getResolvedLibrary(diskPath);
  return result as ResolvedLibraryResult;
}

/// The Dart SDK root the analyzer reads. Under `flutter test` the executable is
/// `flutter_tester`, so walk up to the Flutter root's `bin/cache/dart-sdk`.
String _dartSdkPath() {
  io.Directory dir = io.File(io.Platform.resolvedExecutable).parent;
  for (int i = 0; i < 8; i++) {
    final String candidate = '${dir.path}/bin/cache/dart-sdk';
    if (io.File('$candidate/version').existsSync()) return candidate;
    dir = dir.parent;
  }
  throw StateError(
    'cannot locate a Dart SDK from ${io.Platform.resolvedExecutable}',
  );
}

void main() {
  late final LibraryElement library;
  late final ElementReader reader;
  late final SchemaEvaluator Function() evaluator;
  late final Map<String, Expression> initializers;

  setUpAll(() async {
    final ResolvedLibraryResult resolved = await _resolveSyntheticLibrary();
    library = resolved.element;
    reader = ElementReader();
    evaluator = () => SchemaEvaluator(reader, library);
    // Read initializers from the resolved unit AST: ElementReader.initializerOf
    // comes back empty for elements from `getResolvedLibrary` here.
    initializers = <String, Expression>{
      for (final ResolvedUnitResult unit in resolved.units)
        for (final Declaration declaration in unit.unit.declarations)
          if (declaration is TopLevelVariableDeclaration)
            for (final VariableDeclaration variable
                in declaration.variables.variables)
              if (variable.initializer case final Expression initializer)
                variable.name.lexeme: initializer,
    };
  });

  /// The initializer [Expression] of top-level variable [name], or `null`.
  Expression? initializer(String name) => initializers[name];

  /// The initializer of [name], failing the test when absent.
  Expression initializerOf(String name) {
    final Expression? expression = initializer(name);
    expect(
      expression,
      isNotNull,
      reason: 'no initializer found for "$name" in the synthetic library',
    );
    return expression!;
  }

  group('SchemaEvaluator.tryEvaluate', () {
    test('inlines a Schema.fromMap(<map literal>) verbatim', () {
      // `Schema.fromMap({'type': 'string'})` literal.
      final Map<String, Object?>? result = evaluator().tryEvaluate(
        initializerOf('inlineSchema'),
      );
      expect(result, <String, Object?>{'type': 'string'});
    });

    test('resolves Schema.fromMap(mp) through the named const map', () {
      // `mp` is a top-level `const` map resolved through its own initializer.
      final Map<String, Object?>? result = evaluator().tryEvaluate(
        initializerOf('fromMapSchema'),
      );
      expect(result, <String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{
          'a': <String, Object?>{'type': 'string'},
        },
      });
    });

    test('reads the schema: argument out of a ComponentApi creation', () {
      // the evaluator returns the *schema* map, not the name.
      final Map<String, Object?>? result = evaluator().tryEvaluate(
        initializerOf('api'),
      );
      expect(result, <String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{
          'a': <String, Object?>{'type': 'string'},
        },
      });
      expect(result!.containsKey('name'), isFalse);
    });

    test('follows a chained final Schema reference to the inner map', () {
      // `refSchema` chains to `inlineSchema`.
      final Map<String, Object?>? result = evaluator().tryEvaluate(
        initializerOf('refSchema'),
      );
      expect(result, <String, Object?>{'type': 'string'});
    });

    test('evaluates a Schema.object factory with properties and required', () {
      final Map<String, Object?>? result = evaluator().tryEvaluate(
        initializerOf('objectSchema'),
      );
      expect(result, <String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{
          'a': <String, Object?>{'type': 'string'},
          'b': <String, Object?>{'type': 'number'},
        },
        'required': <Object?>['a'],
      });
    });

    test('evaluates a Schema.combined oneOf with evaluated members', () {
      final Map<String, Object?>? result = evaluator().tryEvaluate(
        initializerOf('combinedSchema'),
      );
      expect(result, <String, Object?>{
        'oneOf': <Object?>[
          <String, Object?>{'type': 'string'},
          <String, Object?>{'type': 'number'},
        ],
      });
    });

    test(
      'resolves CommonSchemasV1.dynamicStringList with a commonTypesRef',
      () {
        // resolves the static getter body and stamps the marker.
        final Map<String, Object?>? result = evaluator().tryEvaluate(
          initializerOf('commonSchema'),
        );
        expect(result, dynamicStringList());
        expect(
          result,
          containsPair(
            'commonTypesRef',
            r'common_types.json#/$defs/DynamicStringList',
          ),
        );
        expect(result!['oneOf'], hasLength(3));
      },
    );

    test('returns null for an unsupported expression', () {
      // neither a Schema factory nor _withRef: failure is reported as null.
      final Map<String, Object?>? result = evaluator().tryEvaluate(
        initializerOf('unsupported'),
      );
      expect(result, isNull);
    });
  });
}
