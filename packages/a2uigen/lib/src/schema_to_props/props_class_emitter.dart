/// Emits the 0.4.0 props/args surface from catalog JSON (D17/D18/D22/D23/D24).
///
/// This is the S3.2 emitter used by `props_from_schema`. It types properties via
/// `CatalogAnalyzer` (D22), emits plain typed fields when the shipped codec
/// schema matches the authored schema, and otherwise emits
/// `A2uiExactCodec`/`A2uiRawCodec` (D23). Descriptions become doc comments and
/// defaults become Dart defaults (D18). `allOf` is split into fields and traits
/// (D17).
library;

import 'package:a2ui_cli/a2ui_cli.dart';
import 'package:a2ui_core/a2ui_core.dart';
import 'package:json_schema_builder/json_schema_builder.dart';

import 'catalog_loader.dart';

/// Coverage counters for the D25 report.
class PropsCoverageReport {
  /// Properties typed by a shipped codec (authored schema matches codec schema).
  int shippedCodec = 0;

  /// Properties emitted with an `A2uiExactCodec` wrapping a typed inner codec.
  int exactCodecTypedInner = 0;

  /// Properties left as `Object?` (raw/unrecognized schema shape).
  int leftAsObject = 0;

  /// Total properties counted.
  int get total => shippedCodec + exactCodecTypedInner + leftAsObject;

  /// Adds [other] into this report.
  void add(PropsCoverageReport other) {
    shippedCodec += other.shippedCodec;
    exactCodecTypedInner += other.exactCodecTypedInner;
    leftAsObject += other.leftAsObject;
  }

  /// Formats the D25 coverage report.
  String format() {
    return 'Coverage: $total properties '
        '(shipped codec: $shippedCodec, '
        'exact codec with typed inner: $exactCodecTypedInner, '
        'left as Object?: $leftAsObject)';
  }
}

/// Result of emitting one catalog.
class CatalogEmission {
  /// Files to write, keyed by file name (relative to out dir).
  final Map<String, String> files;

  /// File names that are scaffolds (write only when absent).
  final Set<String> scaffoldFiles;

  /// D25 coverage report for this emission.
  final PropsCoverageReport coverage;

  /// Creates a result.
  const CatalogEmission({
    required this.files,
    required this.scaffoldFiles,
    required this.coverage,
  });
}

/// Emits 0.4.0 props/args files from loaded catalogs.
class PropsClassEmitter {
  /// Emits all files for [catalog].
  CatalogEmission emitCatalog(LoadedCatalog catalog) {
    final files = <String, String>{};
    final scaffolds = <String>{};
    final analysed = CatalogAnalyzer.analyze(catalog.catalog);
    final coverage = PropsCoverageReport();

    final componentClassNames = <String>[];
    for (final LoadedComponent component in catalog.components) {
      final AnalysedComponentApi? api = analysed.components[component.name];
      final List<String> namedParams = <String>[];
      final String source = _emitComponentFile(
        componentName: component.name,
        schema: component.schema,
        analysed: api,
        enums: analysed.enums,
        objectModels: analysed.objectModels,
        coverage: coverage,
        namedParams: namedParams,
      );
      files['${_snakeCase(component.name)}_props.dart'] = source;

      final String componentClassName = '${component.name}Component';
      componentClassNames.add(componentClassName);
      final String scaffoldName =
          '${_snakeCase(component.name)}_component.dart';
      final _Split split = _splitAllOf(component.schema);
      files[scaffoldName] = _componentScaffold(
        componentName: component.name,
        propsFile: '${_snakeCase(component.name)}_props.dart',
        namedParams: namedParams,
        traits: _traitsForSplit(split, component.schema),
      );
      scaffolds.add(scaffoldName);
    }

    final functionClassNames = <String>[];
    for (final LoadedFunction function in catalog.functions) {
      final AnalysedFunctionApi? api = analysed.functions[function.name];
      final List<String> namedParams = <String>[];
      final String source = _emitFunctionArgsFile(
        functionName: function.name,
        schema: function.argumentSchema,
        analysed: api,
        enums: analysed.enums,
        objectModels: analysed.objectModels,
        coverage: coverage,
        namedParams: namedParams,
      );
      files['${_snakeCase(function.name)}_args.dart'] = source;

      final FunctionApi? fnApi = catalog.catalog.functions[function.name];
      final String dartReturnType = _dartReturnTypeForApi(fnApi);

      final String fnClassName = '${_pascalCase(function.name)}Function';
      functionClassNames.add(fnClassName);
      final String scaffoldName = '${_snakeCase(function.name)}_function.dart';
      final _Split fnSplit = _splitAllOf(function.argumentSchema);
      files[scaffoldName] = _functionScaffold(
        functionName: function.name,
        argsFile: '${_snakeCase(function.name)}_args.dart',
        namedParams: namedParams,
        dartReturnType: dartReturnType,
        traits: _traitsForSplit(fnSplit, function.argumentSchema),
      );
      scaffolds.add(scaffoldName);
    }

    // D24: one catalog definition file listing the component and function classes.
    final String catalogBase = _catalogBaseName(catalog);
    files['${_snakeCase(catalogBase)}_catalog_definition.dart'] =
        _catalogDefinitionFile(
          catalogBase: catalogBase,
          catalog: catalog.catalog,
          componentNames: catalog.components.map((c) => c.name).toList(),
          functionNames: catalog.functions.map((f) => f.name).toList(),
          componentClassNames: componentClassNames,
          functionClassNames: functionClassNames,
        );

    return CatalogEmission(
      files: files,
      scaffoldFiles: scaffolds,
      coverage: coverage,
    );
  }

  /// Back-compat entry used by old code paths; emits just the props source.
  String emitComponent({
    required String componentName,
    required Map<String, Object?> schema,
    Set<String> writable = const <String>{},
    String? description,
  }) {
    final catalog = CatalogApi(
      id: 'temp',
      components: <ComponentApi>[
        ComponentApi(name: componentName, schema: Schema.fromMap(schema)),
      ],
      functions: const <FunctionApi>[],
    );
    final analysed = CatalogAnalyzer.analyze(catalog);
    return _emitComponentFile(
      componentName: componentName,
      schema: schema,
      analysed: analysed.components[componentName],
      enums: analysed.enums,
      objectModels: analysed.objectModels,
    );
  }
}

class _NestedClass {
  _NestedClass(this.name, this.lines);
  final String name;
  final List<String> lines;
}

class _FieldEmission {
  _FieldEmission(this.lines, {this.paramLine});
  final List<String> lines;

  /// The named-parameter declaration for the new-style build/call method,
  /// e.g. `required String name` or `@A2uiGenProp(...) Object? value = null`.
  final String? paramLine;
}

class _Split {
  _Split({required this.keptMembers, required this.objectMember});
  final List<Object?> keptMembers;
  final Map<String, Object?>? objectMember;
}

// ---------------------------------------------------------------------------
// File emission
// ---------------------------------------------------------------------------

String _emitComponentFile({
  required String componentName,
  required Map<String, Object?> schema,
  required AnalysedComponentApi? analysed,
  required Map<String, EnumType> enums,
  required Map<String, AnalysedObjectModel> objectModels,
  PropsCoverageReport? coverage,
  List<String>? namedParams,
}) {
  final _Split split = _splitAllOf(schema);
  final Map<String, Object?> propsSchema = split.objectMember ?? schema;
  final Map<String, Object?> properties = _asStringKeyedMap(
    propsSchema['properties'],
  );
  final Set<String> required = _requiredOf(propsSchema);

  final lines = <String>[];
  lines.add('// GENERATED CODE - DO NOT MODIFY BY HAND');
  lines.add('// ignore_for_file: type=lint');
  lines.add('');

  final String className = '${componentName}Props';
  final String description =
      (schema['description'] as String?) ??
      (propsSchema['description'] as String?) ??
      '';
  if (description.isNotEmpty) {
    lines.add('/// ${_escapeDoc(description)}');
  }

  // D17: traits kept on props class for compatibility and also emitted on component/function annotation.
  final Map<String, Object?>? traits = _traitsForSplit(split, schema);
  final String traitsArg = traits == null
      ? ''
      : 'traits: ${_dartLiteral(traits)}, ';
  lines.add('@A2uiGenProps(${traitsArg.isEmpty ? '' : traitsArg})');
  lines.add('abstract class $className({');

  final List<_NestedClass> nested = <_NestedClass>[];
  for (final MapEntry<String, Object?> entry in properties.entries) {
    final String name = entry.key;
    if (name == 'component' || name == 'weight') continue;
    final Map<String, Object?> propSchema = _asStringKeyedMap(entry.value);
    final PropertyDescriptor? desc = analysed?.properties[name];
    final _FieldEmission field = _emitField(
      name: name,
      propSchema: propSchema,
      descriptor: desc,
      required: required.contains(name),
      ownerName: className,
      enums: enums,
      objectModels: objectModels,
      nested: nested,
      coverage: coverage,
    );
    lines.addAll(field.lines);
    if (namedParams != null && field.paramLine != null) {
      namedParams.add(field.paramLine!);
    }
  }

  lines.add('}) with _\$$className;');

  for (final _NestedClass n in nested) {
    lines.add('');
    lines.addAll(n.lines);
  }

  return '${lines.join('\n')}\n';
}

String _emitFunctionArgsFile({
  required String functionName,
  required Map<String, Object?> schema,
  required AnalysedFunctionApi? analysed,
  required Map<String, EnumType> enums,
  required Map<String, AnalysedObjectModel> objectModels,
  PropsCoverageReport? coverage,
  List<String>? namedParams,
}) {
  final _Split split = _splitAllOf(schema);
  final Map<String, Object?> propsSchema = split.objectMember ?? schema;
  final Map<String, Object?> properties = _asStringKeyedMap(
    propsSchema['properties'],
  );
  final Set<String> required = _requiredOf(propsSchema);

  final lines = <String>[];
  lines.add('// GENERATED CODE - DO NOT MODIFY BY HAND');
  lines.add('// ignore_for_file: type=lint');
  lines.add('');

  final String className = '${_pascalCase(functionName)}Args';
  final String description =
      (schema['description'] as String?) ??
      (propsSchema['description'] as String?) ??
      '';
  if (description.isNotEmpty) {
    lines.add('/// ${_escapeDoc(description)}');
  }
  final Map<String, Object?>? traits = _traitsForSplit(split, schema);
  final String traitsArg = traits == null
      ? ''
      : 'traits: ${_dartLiteral(traits)}, ';
  lines.add('@A2uiGenProps(${traitsArg.isEmpty ? '' : traitsArg})');
  lines.add('abstract class $className({');

  final List<_NestedClass> nested = <_NestedClass>[];
  for (final MapEntry<String, Object?> entry in properties.entries) {
    final String name = entry.key;
    final Map<String, Object?> propSchema = _asStringKeyedMap(entry.value);
    final PropertyDescriptor? desc = analysed?.parameters[name];
    final _FieldEmission field = _emitField(
      name: name,
      propSchema: propSchema,
      descriptor: desc,
      required: required.contains(name),
      ownerName: className,
      enums: enums,
      objectModels: objectModels,
      nested: nested,
      coverage: coverage,
    );
    lines.addAll(field.lines);
    if (namedParams != null && field.paramLine != null) {
      namedParams.add(field.paramLine!);
    }
  }

  lines.add('}) with _\$$className;');

  for (final _NestedClass n in nested) {
    lines.add('');
    lines.addAll(n.lines);
  }
  return '${lines.join('\n')}\n';
}

_FieldEmission _emitField({
  required String name,
  required Map<String, Object?> propSchema,
  required PropertyDescriptor? descriptor,
  required bool required,
  required String ownerName,
  required Map<String, EnumType> enums,
  required Map<String, AnalysedObjectModel> objectModels,
  required List<_NestedClass> nested,
  PropsCoverageReport? coverage,
}) {
  final lines = <String>[];
  final String? description =
      propSchema['description'] as String? ?? descriptor?.description;
  if (description != null && description.isNotEmpty) {
    for (final String line in description.split('\n')) {
      lines.add('  /// ${_escapeDoc(line)}');
    }
  }

  final _TypeDecision decision = _decideType(
    name: name,
    propSchema: propSchema,
    descriptor: descriptor,
    required: required,
    ownerName: ownerName,
    enums: enums,
    objectModels: objectModels,
    nested: nested,
    coverage: coverage,
  );

  final StringBuffer sb = StringBuffer();
  sb.write('  ');
  if (decision.propAnnotation != null) {
    sb.write('@A2uiGenProp(');
    sb.write(decision.propAnnotation);
    sb.write(') ');
  }
  if (required) sb.write('required ');
  sb.write('final ');
  sb.write(decision.dartType);
  sb.write(' ');
  sb.write(name);
  if (decision.defaultLiteral != null) {
    sb.write(' = ');
    sb.write(decision.defaultLiteral);
  }
  sb.write(',');
  lines.add(sb.toString());

  // Named-param form for the new-style build/call method (Step 2).
  final StringBuffer pb = StringBuffer();
  if (decision.propAnnotation != null) {
    pb.write('@A2uiGenProp(');
    pb.write(decision.propAnnotation);
    pb.write(') ');
  }
  if (required) pb.write('required ');
  pb.write(decision.dartType);
  pb.write(' ');
  pb.write(name);
  if (decision.defaultLiteral != null) {
    pb.write(' = ');
    pb.write(decision.defaultLiteral);
  }
  return _FieldEmission(lines, paramLine: pb.toString());
}

class _TypeDecision {
  _TypeDecision({
    required this.dartType,
    this.propAnnotation,
    this.defaultLiteral,
  });
  final String dartType;
  final String? propAnnotation;
  final String? defaultLiteral;
}

_TypeDecision _decideType({
  required String name,
  required Map<String, Object?> propSchema,
  required PropertyDescriptor? descriptor,
  required bool required,
  required String ownerName,
  required Map<String, EnumType> enums,
  required Map<String, AnalysedObjectModel> objectModels,
  required List<_NestedClass> nested,
  PropsCoverageReport? coverage,
}) {
  final Object? defaultValue =
      propSchema['default'] ?? descriptor?.defaultValue;

  // Determine dart type and inner codec from descriptor (D22).
  final _CodecInfo info = _codecForDescriptor(
    descriptor: descriptor,
    propSchema: propSchema,
    ownerName: ownerName,
    fieldName: name,
    enums: enums,
    objectModels: objectModels,
    nested: nested,
    coverage: coverage,
  );

  final String? defaultLiteral = defaultValue == null
      ? null
      : _dartLiteral(defaultValue);

  // D23: compare authored property schema to shipped codec schema.
  final Map<String, Object?>? shippedSchema = info.shippedSchema;
  final bool matches =
      shippedSchema != null && _deepEquals(shippedSchema, propSchema);

  if (matches) {
    // Plain and typed.
    final String dartType = _dartTypeFor(
      info,
      required: required,
      hasDefault: defaultValue != null,
    );
    // D18: description is a doc comment, not in annotation. Default is Dart default.
    // We may still need role carriers in future; for now none.
    // If there is a default and it's also in schema, D18 says Dart default is the
    // only source of schema default - which is satisfied by emitting as Dart default.
    // No annotation needed unless there are other things (format/minimum/etc. handled by codec).
    coverage?.shippedCodec++;
    return _TypeDecision(
      dartType: dartType,
      propAnnotation: null,
      defaultLiteral: defaultLiteral,
    );
  }

  // Not equal: D23 exact codec. If unrecognized shape -> Object? with A2uiRawCodec.
  if (!info.recognized) {
    final List<String> args = <String>[];
    // D18: description is doc comment, do NOT also put into annotation unless needed.
    // But for exact codec the schema is authored verbatim; description inside it is fine.
    final String inner = 'A2uiRawCodec(${_dartLiteral(propSchema)})';
    args.add('codec: $inner');
    coverage?.leftAsObject++;
    return _TypeDecision(
      dartType: 'Object?',
      propAnnotation: args.join(', '),
      defaultLiteral: null,
    );
  }

  final String inner =
      info.codecExpression ?? 'A2uiRawCodec(${_dartLiteral(propSchema)})';
  final List<String> args = <String>[];
  args.add('codec: const A2uiExactCodec(${_dartLiteral(propSchema)}, $inner)');
  // D18: if default exists, prefer Dart default but only when type is not dynamic wrapper confusion.
  // For exact codec properties, keep Dart default when we have a meaningful typed default.
  final String dartType = _dartTypeFor(
    info,
    required: required,
    hasDefault: defaultValue != null,
  );
  coverage?.exactCodecTypedInner++;
  return _TypeDecision(
    dartType: dartType,
    propAnnotation: args.join(', '),
    defaultLiteral: defaultLiteral,
  );
}

class _CodecInfo {
  _CodecInfo({
    required this.recognized,
    this.dartType,
    this.codecExpression,
    this.shippedSchema,
    this.isEnum = false,
    this.enumTypeName,
  });
  final bool recognized;
  final String? dartType; // non-nullable base type
  final String? codecExpression;
  final Map<String, Object?>? shippedSchema;
  final bool isEnum;
  final String? enumTypeName;
}

_CodecInfo _codecForDescriptor({
  required PropertyDescriptor? descriptor,
  required Map<String, Object?> propSchema,
  required String ownerName,
  required String fieldName,
  required Map<String, EnumType> enums,
  required Map<String, AnalysedObjectModel> objectModels,
  required List<_NestedClass> nested,
  PropsCoverageReport? coverage,
}) {
  final TypeDescriptor? type = descriptor?.type;
  if (type == null) {
    // Fallback: try to infer from schema shape.
    return _codecFromSchemaShape(propSchema);
  }
  return _codecForType(
    type: type,
    propSchema: propSchema,
    ownerName: ownerName,
    fieldName: fieldName,
    enums: enums,
    objectModels: objectModels,
    nested: nested,
    coverage: coverage,
  );
}

_CodecInfo _codecForType({
  required TypeDescriptor type,
  required Map<String, Object?> propSchema,
  required String ownerName,
  required String fieldName,
  required Map<String, EnumType> enums,
  required Map<String, AnalysedObjectModel> objectModels,
  required List<_NestedClass> nested,
  PropsCoverageReport? coverage,
}) {
  if (type is PrimitiveType) {
    switch (type.primitive) {
      case PrimitiveKind.string:
        return _CodecInfo(
          recognized: true,
          dartType: 'String',
          codecExpression: 'plainString',
          shippedSchema: const <String, Object?>{'type': 'string'},
        );
      case PrimitiveKind.integer:
        return _CodecInfo(
          recognized: true,
          dartType: 'int',
          codecExpression: 'integer',
          shippedSchema:
              null, // integer has no plain schema match; exact when differs
        );
      case PrimitiveKind.float:
        return _CodecInfo(
          recognized: true,
          dartType: 'num',
          codecExpression: 'number',
          shippedSchema: const <String, Object?>{'type': 'number'},
        );
      case PrimitiveKind.boolean:
        return _CodecInfo(
          recognized: true,
          dartType: 'bool',
          codecExpression: 'plainBoolean',
          shippedSchema: const <String, Object?>{'type': 'boolean'},
        );
      case PrimitiveKind.any:
        return _CodecInfo(
          recognized: false,
          dartType: 'Object?',
          codecExpression: 'any',
          shippedSchema: const <String, Object?>{},
        );
    }
  }
  if (type is DynamicType) {
    final TypeDescriptor inner = type.inner;
    if (inner is PrimitiveType) {
      switch (inner.primitive) {
        case PrimitiveKind.string:
          return _CodecInfo(
            recognized: true,
            dartType: 'String',
            codecExpression: 'string',
            shippedSchema: _dynamicStringSchema(),
          );
        case PrimitiveKind.integer:
          return _CodecInfo(
            recognized: true,
            dartType: 'int',
            codecExpression: 'integer',
            shippedSchema: _dynamicNumberSchema(),
          );
        case PrimitiveKind.float:
          return _CodecInfo(
            recognized: true,
            dartType: 'num',
            codecExpression: 'number',
            shippedSchema: _dynamicNumberSchema(),
          );
        case PrimitiveKind.boolean:
          return _CodecInfo(
            recognized: true,
            dartType: 'bool',
            codecExpression: 'boolean',
            shippedSchema: _dynamicBooleanSchema(),
          );
        case PrimitiveKind.any:
          return _CodecInfo(
            recognized: true,
            dartType: 'Object?',
            codecExpression: 'dynamicValue',
            shippedSchema: _dynamicValueSchema(),
          );
      }
    }
    if (inner is ListType && inner.elementType is PrimitiveType) {
      final PrimitiveKind pk = (inner.elementType as PrimitiveType).primitive;
      if (pk == PrimitiveKind.string) {
        return _CodecInfo(
          recognized: true,
          dartType: 'List<String>',
          codecExpression: 'stringList',
          shippedSchema: _dynamicStringListSchema(),
        );
      }
    }
    // Dynamic wrapper over unknown inner - treat as dynamicValue/any.
    return _CodecInfo(
      recognized: false,
      dartType: 'Object?',
      codecExpression: 'dynamicValue',
      shippedSchema: _dynamicValueSchema(),
    );
  }
  if (type is EnumType) {
    final String enumTypeName = type.name;
    // Ensure enum class is emitted.
    _ensureEnumClass(nested, enumTypeName, type);
    final String codecName = '${_lowerCamel(enumTypeName)}Codec';
    return _CodecInfo(
      recognized: true,
      dartType: enumTypeName,
      codecExpression: codecName,
      shippedSchema: <String, Object?>{
        'type': 'string',
        'enum': <Object?>[...type.values],
      },
      isEnum: true,
      enumTypeName: enumTypeName,
    );
  }
  if (type is ListType) {
    final TypeDescriptor el = type.elementType;
    if (el is PrimitiveType) {
      switch (el.primitive) {
        case PrimitiveKind.string:
          return _CodecInfo(
            recognized: true,
            dartType: 'List<String>',
            codecExpression: 'stringList',
            shippedSchema: _dynamicStringListSchema(),
          );
        case PrimitiveKind.boolean:
          return _CodecInfo(
            recognized: true,
            dartType: 'List<bool>',
            codecExpression: 'booleanList',
            shippedSchema: _booleanListSchema(),
          );
        case PrimitiveKind.integer:
        case PrimitiveKind.float:
          return _CodecInfo(
            recognized: true,
            dartType: 'List<num>',
            codecExpression: 'numberList',
            shippedSchema: _numberListSchema(),
          );
        case PrimitiveKind.any:
          break;
      }
    }
    if (el is ObjectModelType) {
      final String nestedTypeName = el.name;
      _ensureNestedObjectClass(
        nested,
        nestedTypeName,
        objectModels,
        enums,
        coverage: coverage,
      );
      final String codecName = '${_lowerCamel(nestedTypeName)}Codec';
      // shipped schema for array of nested is not a simple constant; treat as
      // not equal unless we compute. We'll mark recognized but no shippedSchema
      // so comparison fails unless exact match computed elsewhere. Safer: null.
      return _CodecInfo(
        recognized: true,
        dartType: 'List<$nestedTypeName>',
        codecExpression: codecName,
        shippedSchema: null,
      );
    }
    return _CodecInfo(
      recognized: false,
      dartType: 'Object?',
      codecExpression: null,
      shippedSchema: null,
    );
  }
  if (type is ObjectModelType) {
    final String nestedTypeName = type.name;
    _ensureNestedObjectClass(
      nested,
      nestedTypeName,
      objectModels,
      enums,
      coverage: coverage,
    );
    final String codecName = '${_lowerCamel(nestedTypeName)}Codec';
    return _CodecInfo(
      recognized: true,
      dartType: nestedTypeName,
      codecExpression: codecName,
      shippedSchema: null,
    );
  }
  if (type is ActionType) {
    // Action is a role carrier in 0.3.x, but 0.4.0 surface? Treat as
    // recognized with no shipped codec constant; use raw/exact as needed.
    // For now emit as Object? with raw codec if schema differs; but action
    // schemas usually match. We'll mark unrecognized-typed-as-Object? unless
    // we can keep it.
    return _CodecInfo(
      recognized: false,
      dartType: 'Object?',
      codecExpression: null,
      shippedSchema: null,
    );
  }
  if (type is ComponentRefType) {
    return _CodecInfo(
      recognized: false,
      dartType: 'Object?',
      codecExpression: null,
      shippedSchema: null,
    );
  }
  if (type is ComponentListType) {
    return _CodecInfo(
      recognized: false,
      dartType: 'Object?',
      codecExpression: null,
      shippedSchema: null,
    );
  }
  if (type is DataBindingType) {
    return _CodecInfo(
      recognized: true,
      dartType: 'Object?',
      codecExpression: 'dynamicValue',
      shippedSchema: _dynamicValueSchema(),
    );
  }

  // UnionType, MapType, AccessibilityType, CheckRuleType etc.
  if (type is UnionType) {
    // If it's DataBinding|FunctionCall|concrete -> dynamic-ish, not directly a shipped codec.
    return _CodecInfo(
      recognized: false,
      dartType: 'Object?',
      codecExpression: null,
      shippedSchema: null,
    );
  }

  return _CodecInfo(
    recognized: false,
    dartType: 'Object?',
    codecExpression: null,
    shippedSchema: null,
  );
}

_CodecInfo _codecFromSchemaShape(Map<String, Object?> propSchema) {
  // Fallback when analyzer didn't give a descriptor.
  final Object? type = propSchema['type'];
  if (type == 'string' && propSchema['enum'] is List) {
    return _CodecInfo(
      recognized: false,
      dartType: 'Object?',
      codecExpression: null,
      shippedSchema: null,
    );
  }
  if (type == 'string') {
    return _CodecInfo(
      recognized: true,
      dartType: 'String',
      codecExpression: 'plainString',
      shippedSchema: const <String, Object?>{'type': 'string'},
    );
  }
  if (type == 'number') {
    return _CodecInfo(
      recognized: true,
      dartType: 'num',
      codecExpression: 'plainNumber',
      shippedSchema: const <String, Object?>{'type': 'number'},
    );
  }
  if (type == 'integer') {
    return _CodecInfo(
      recognized: true,
      dartType: 'int',
      codecExpression: 'integer',
      shippedSchema: null,
    );
  }
  if (type == 'boolean') {
    return _CodecInfo(
      recognized: true,
      dartType: 'bool',
      codecExpression: 'plainBoolean',
      shippedSchema: const <String, Object?>{'type': 'boolean'},
    );
  }
  return _CodecInfo(
    recognized: false,
    dartType: 'Object?',
    codecExpression: null,
    shippedSchema: null,
  );
}

String _dartTypeFor(
  _CodecInfo info, {
  required bool required,
  required bool hasDefault,
}) {
  final String base = info.dartType ?? 'Object?';
  if (base == 'Object?') return 'Object?';
  if (required || hasDefault) return base;
  return '$base?';
}

// ---------------------------------------------------------------------------
// D17 allOf split
// ---------------------------------------------------------------------------

_Split _splitAllOf(Map<String, Object?> schema) {
  final Object? allOf = schema['allOf'];
  if (allOf is! List) {
    return _Split(keptMembers: const <Object?>[], objectMember: null);
  }
  final kept = <Object?>[];
  Map<String, Object?>? objectMember;
  for (final Object? member in allOf) {
    if (member is Map && member.containsKey('properties')) {
      // D17: member with properties is the fields member.
      objectMember = _asStringKeyedMap(member);
    } else {
      kept.add(member);
    }
  }
  return _Split(keptMembers: kept, objectMember: objectMember);
}

Map<String, Object?>? _traitsForSplit(
  _Split split,
  Map<String, Object?> schema,
) {
  if (split.keptMembers.isEmpty && split.objectMember == null) return null;
  if (split.objectMember == null) {
    // no allOf split to do
    return null;
  }
  // D17: emit traits with allOf containing kept members. Also preserve
  // unevaluatedProperties etc from schema-level if present.
  final traits = <String, Object?>{};
  if (split.keptMembers.isNotEmpty) {
    // The kept members go into traits.allOf per D17 convention as mixins.
    traits['allOf'] = <Object?>[...split.keptMembers];
  }
  // Preserve schema-level keys that are not structural.
  for (final String key in const <String>[
    'unevaluatedProperties',
    'additionalProperties',
  ]) {
    if (schema.containsKey(key) && !traits.containsKey(key)) {
      traits[key] = schema[key]!;
    }
  }
  // Also keep top-level unevaluatedProperties from the object member? no, D17 says
  // member with properties becomes fields.
  return traits.isEmpty ? null : traits;
}

// ---------------------------------------------------------------------------
// Nested / enum helpers
// ---------------------------------------------------------------------------

void _ensureNestedObjectClass(
  List<_NestedClass> nested,
  String typeName,
  Map<String, AnalysedObjectModel> objectModels,
  Map<String, EnumType> enums, {
  PropsCoverageReport? coverage,
}) {
  if (nested.any((n) => n.name == typeName)) return;
  final AnalysedObjectModel? model = objectModels[typeName];
  if (model == null) return;
  final lines = <String>[];
  if (model.description != null && model.description!.isNotEmpty) {
    lines.add('/// ${_escapeDoc(model.description!)}');
  }
  lines.add('@A2uiGenProps()');
  lines.add('abstract class $typeName({');
  final List<_NestedClass> inner = <_NestedClass>[];
  for (final MapEntry<String, PropertyDescriptor> entry
      in model.properties.entries) {
    final String name = entry.key;
    final PropertyDescriptor desc = entry.value;
    // Build a minimal authored schema for comparison from descriptor.
    final Map<String, Object?> propSchema = _schemaFromDescriptor(desc);
    final _FieldEmission field = _emitField(
      name: name,
      propSchema: propSchema,
      descriptor: desc,
      required: desc.isRequired,
      ownerName: typeName,
      enums: enums,
      objectModels: objectModels,
      nested: inner,
      coverage: coverage,
    );
    lines.addAll(field.lines);
  }
  lines.add('}) with _\$$typeName;');
  nested.add(_NestedClass(typeName, lines));
  // Add inner nested after.
  for (final _NestedClass n in inner) {
    if (!nested.any((x) => x.name == n.name)) nested.add(n);
  }
}

void _ensureEnumClass(
  List<_NestedClass> nested,
  String enumTypeName,
  EnumType type,
) {
  if (nested.any((n) => n.name == enumTypeName)) return;
  // Generate an enum class that satisfies the structural enum contract.
  final lines = <String>[];
  if (type.description != null && type.description!.isNotEmpty) {
    lines.add('/// ${_escapeDoc(type.description!)}');
  }
  lines.add('enum $enumTypeName {');
  for (int i = 0; i < type.values.length; i++) {
    final Object v = type.values[i];
    final String wire = v.toString();
    final String member = _enumMemberName(wire, i);
    final String comma = i == type.values.length - 1 ? ';' : ',';
    lines.add("  $member('$wire')$comma");
  }
  lines.add('');
  lines.add('  const $enumTypeName(this.wire);');
  lines.add('');
  lines.add('  final String wire;');
  lines.add('');
  lines.add("  String toJson() => wire;");
  lines.add('');
  lines.add('  static $enumTypeName? fromJson(String? value) {');
  lines.add('    for (final $enumTypeName v in values) {');
  lines.add('      if (v.wire == value) return v;');
  lines.add('    }');
  lines.add('    return null;');
  lines.add('  }');
  lines.add('}');
  nested.add(_NestedClass(enumTypeName, lines));
}

String _enumMemberName(String wire, int index) {
  // Simple sanitization.
  var name = wire.replaceAll(RegExp(r'[^a-zA-Z0-9_]'), '_');
  if (name.isEmpty) name = 'value$index';
  if (RegExp(r'^[0-9]').hasMatch(name)) name = '_$name';
  const reserved = <String>{
    'class',
    'default',
    'switch',
    'case',
    'const',
    'final',
    'var',
    'void',
    'if',
    'else',
    'for',
    'while',
    'do',
    'return',
    'true',
    'false',
    'null',
    'in',
    'is',
    'new',
    'this',
    'super',
    'extends',
    'with',
    'implements',
    'static',
    'enum',
    'assert',
    'break',
    'continue',
    'try',
    'catch',
    'finally',
    'throw',
    'rethrow',
    'import',
    'export',
    'part',
    'library',
    'show',
    'hide',
    'as',
    'on',
    'type',
    'late',
    'required',
    'abstract',
    'covariant',
    'factory',
    'get',
    'set',
    'operator',
    'external',
    'async',
    'await',
    'yield',
    'sync',
  };
  if (reserved.contains(name)) name = '${name}_';
  return name;
}

Map<String, Object?> _schemaFromDescriptor(PropertyDescriptor desc) {
  // Minimal schema reconstruction for nested object models where we don't have
  // the original authored property schema.
  final out = <String, Object?>{};
  final TypeDescriptor t = desc.type;
  if (t is PrimitiveType) {
    out['type'] = switch (t.primitive) {
      PrimitiveKind.string => 'string',
      PrimitiveKind.integer => 'integer',
      PrimitiveKind.float => 'number',
      PrimitiveKind.boolean => 'boolean',
      PrimitiveKind.any => 'object',
    };
  } else if (t is DynamicType) {
    final inner = t.inner;
    if (inner is PrimitiveType) {
      if (inner.primitive == PrimitiveKind.string) {
        return _dynamicStringSchema();
      } else if (inner.primitive == PrimitiveKind.float ||
          inner.primitive == PrimitiveKind.integer) {
        return _dynamicNumberSchema();
      } else if (inner.primitive == PrimitiveKind.boolean) {
        return _dynamicBooleanSchema();
      } else if (inner.primitive == PrimitiveKind.any) {
        return _dynamicValueSchema();
      }
    }
  } else if (t is EnumType) {
    out['type'] = 'string';
    out['enum'] = <Object?>[...t.values];
  }
  if (desc.description != null) out['description'] = desc.description;
  if (desc.defaultValue != null) out['default'] = desc.defaultValue;
  return out;
}

// ---------------------------------------------------------------------------
// Scaffolds & catalog definition (D24)
// ---------------------------------------------------------------------------

String _componentScaffold({
  required String componentName,
  required String propsFile,
  List<String> namedParams = const <String>[],
  Map<String, Object?>? traits,
}) {
  final className = '${componentName}Component';
  final String paramsBlock = <String>[
    ...namedParams.map((String p) => '    $p,'),
    '    required BuildContext context,',
    '    required A2uiGenNode node,',
  ].join('\n');
  final String traitsArg = traits == null
      ? ''
      : ', traits: ${_dartLiteral(traits)}';
  return '''// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint

import 'package:a2ui_core/a2ui_core.dart';
import 'package:a2uigen_annotation/a2uigen_annotation.dart';

part '${_snakeCase(componentName)}_component.a2ui.g.dart';

@A2uiGenComponent('$componentName'$traitsArg)
class $className extends \$$className {
  const $className();

  static const ComponentSpec spec = \$$className.spec;

  static Widget build({
$paramsBlock
  }) =>
      throw UnimplementedError();
}
''';
}

String _functionScaffold({
  required String functionName,
  required String argsFile,
  List<String> namedParams = const <String>[],
  String dartReturnType = 'Object?',
  Map<String, Object?>? traits,
}) {
  final className = '${_pascalCase(functionName)}Function';
  final String paramsBlock = <String>[
    ...namedParams.map((String p) => '    $p,'),
    '    required DataContext context,',
  ].join('\n');
  final String body = dartReturnType == 'void'
      ? '{\n    throw UnimplementedError();\n  }'
      : '=>\n      throw UnimplementedError();';
  final String traitsArg = traits == null
      ? ''
      : ', traits: ${_dartLiteral(traits)}';
  return '''// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint

import 'package:a2ui_core/a2ui_core.dart';
import 'package:a2uigen_annotation/a2uigen_annotation.dart';

part '${_snakeCase(functionName)}_function.a2ui.g.dart';

@A2uiGenFunction('$functionName'$traitsArg)
class $className extends \$$className {
  const $className();

  static const FunctionSpec spec = \$$className.spec;

  static $dartReturnType call({
$paramsBlock
  }) $body
}
''';
}

String _catalogDefinitionFile({
  required String catalogBase,
  required CatalogApi catalog,
  required List<String> componentNames,
  required List<String> functionNames,
  required List<String> componentClassNames,
  required List<String> functionClassNames,
}) {
  final lines = <String>[];
  lines.add('// GENERATED CODE - DO NOT MODIFY BY HAND');
  lines.add('// ignore_for_file: type=lint');
  lines.add('');
  lines.add("import 'package:a2uigen_annotation/a2uigen_annotation.dart';");
  lines.add('');
  for (final name in componentNames) {
    lines.add("import '${_snakeCase(name)}_component.dart';");
  }
  for (final name in functionNames) {
    lines.add("import '${_snakeCase(name)}_function.dart';");
  }
  lines.add('');
  lines.add(
    "part '${_snakeCase(catalogBase)}_catalog_definition.a2ui.g.dart';",
  );
  lines.add('');
  lines.add('@A2uiGenCatalog(');
  lines.add("  id: '${_escape(catalog.id)}',");
  if (catalog.title != null) {
    lines.add("  title: '${_escape(catalog.title!)}',");
  }
  if (catalog.description != null) {
    lines.add("  description: '${_escape(catalog.description!)}',");
  }
  lines.add("  protocolVersion: '${catalog.protocolVersion?.name ?? 'v0_9'}',");
  lines.add('  components: <ComponentSpec>[');
  for (final c in componentClassNames) {
    lines.add('    $c.spec,');
  }
  lines.add('  ],');
  lines.add('  functions: <FunctionSpec>[');
  for (final f in functionClassNames) {
    lines.add('    $f.spec,');
  }
  lines.add('  ],');
  lines.add(')');
  lines.add('class ${_pascalCase(catalogBase)}CatalogDefinition {');
  lines.add('  const ${_pascalCase(catalogBase)}CatalogDefinition();');
  lines.add('}');
  lines.add('');
  return lines.join('\n');
}

String _dartReturnTypeForApi(FunctionApi? api) {
  final A2uiReturnType? rt = api?.returnType;
  if (rt == null) return 'void';
  if (rt == A2uiReturnType.string) return 'String';
  if (rt == A2uiReturnType.number) return 'num';
  if (rt == A2uiReturnType.boolean) return 'bool';
  if (rt == A2uiReturnType.array) return 'List<Object?>';
  if (rt == A2uiReturnType.object) return 'Map<String, Object?>';
  if (rt == A2uiReturnType.any) return 'Object?';
  if (rt == A2uiReturnType.void_) return 'void';
  // Fallback: use name.
  return switch (rt.name) {
    'string' => 'String',
    'number' => 'num',
    'integer' => 'int',
    'boolean' => 'bool',
    'array' => 'List<Object?>',
    'object' => 'Map<String, Object?>',
    'any' => 'Object?',
    'void_' || 'void' => 'void',
    _ => 'Object?',
  };
}

String _catalogBaseName(LoadedCatalog loaded) {
  // Use catalog id segments to build a stable, unique base name.
  // e.g. .../basic/v1/catalog.json -> basic_v1 (distinct per version).
  final String id = loaded.catalog.id;
  final Uri? uri = Uri.tryParse(id);
  if (uri != null && uri.pathSegments.isNotEmpty) {
    final segs = uri.pathSegments
        .where((s) => s.isNotEmpty && s != 'catalog.json')
        .toList();
    if (segs.isNotEmpty) {
      // Drop common non-distinguishing container segments.
      final meaningful = segs
          .where(
            (s) => s != 'catalogs' && s != 'specification' && s != 'assets',
          )
          .toList();
      final picked = meaningful.isNotEmpty ? meaningful : segs;
      if (picked.length >= 2) {
        return '${picked[picked.length - 2]}_${picked.last}'.replaceAll(
          '.json',
          '',
        );
      }
      return picked.last.replaceAll('.json', '');
    }
  }
  // Fallback: sanitize the raw id.
  final sanitized = id.replaceAll(RegExp(r'[^a-zA-Z0-9]+'), '_').trim();
  return sanitized.isEmpty ? 'catalog' : sanitized;
}

// ---------------------------------------------------------------------------
// Schema constants for shipped codecs (for D23 comparison)
// ---------------------------------------------------------------------------

Map<String, Object?> _dynamicStringSchema() => <String, Object?>{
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
};

Map<String, Object?> _dynamicNumberSchema() => <String, Object?>{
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
};

Map<String, Object?> _dynamicBooleanSchema() => <String, Object?>{
  'oneOf': <Object?>[
    <String, Object?>{'type': 'boolean'},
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
  'commonTypesRef': 'common_types.json#/\$defs/DynamicBoolean',
};

Map<String, Object?> _dynamicStringListSchema() => <String, Object?>{
  'oneOf': <Object?>[
    <String, Object?>{
      'type': 'array',
      'items': <String, Object?>{'type': 'string'},
    },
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
  'commonTypesRef': 'common_types.json#/\$defs/DynamicStringList',
};

Map<String, Object?> _dynamicValueSchema() => <String, Object?>{
  'oneOf': <Object?>[
    <String, Object?>{'type': 'string'},
    <String, Object?>{'type': 'number'},
    <String, Object?>{'type': 'boolean'},
    <String, Object?>{'type': 'array'},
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
  'commonTypesRef': 'common_types.json#/\$defs/DynamicValue',
};

Map<String, Object?> _booleanListSchema() => <String, Object?>{
  'type': 'array',
  'items': <String, Object?>{
    'commonTypesRef': 'common_types.json#/\$defs/DynamicBoolean',
  },
};

Map<String, Object?> _numberListSchema() => <String, Object?>{
  'oneOf': <Object?>[
    <String, Object?>{
      'type': 'array',
      'items': <String, Object?>{
        'commonTypesRef': 'common_types.json#/\$defs/DynamicNumber',
      },
    },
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
};

// ---------------------------------------------------------------------------
// Utilities
// ---------------------------------------------------------------------------

Map<String, Object?> _asStringKeyedMap(Object? value) {
  if (value is Map<String, Object?>) return value;
  if (value is Map) {
    return <String, Object?>{
      for (final MapEntry<Object?, Object?> e in value.entries)
        if (e.key is String) e.key! as String: e.value,
    };
  }
  return const <String, Object?>{};
}

Set<String> _requiredOf(Map<String, Object?> schema) {
  final Object? required = schema['required'];
  if (required is List) {
    return <String>{
      for (final Object? v in required)
        if (v is String) v,
    };
  }
  return const <String>{};
}

bool _deepEquals(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final Object? key in a.keys) {
      if (!b.containsKey(key)) return false;
      if (!_deepEquals(a[key], b[key])) return false;
    }
    return true;
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (!_deepEquals(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}

String _dartLiteral(Object? value) {
  if (value == null) return 'null';
  if (value is String) return "'${_escape(value)}'";
  if (value is num || value is bool) return value.toString();
  if (value is List) {
    final items = value.map(_dartLiteral).join(', ');
    return '<Object?>[$items]';
  }
  if (value is Map) {
    final entries = value.entries
        .map((e) => '${_dartLiteral(e.key)}: ${_dartLiteral(e.value)}')
        .join(', ');
    return '<String, Object?>{$entries}';
  }
  return "'${_escape(value.toString())}'";
}

String _escape(String s) => s
    .replaceAll('\\', '\\\\')
    .replaceAll("'", "\\'")
    .replaceAll(r'$', r'\$')
    .replaceAll('\n', '\\n');

String _escapeDoc(String s) => s.replaceAll('\n', ' ').trim();

String _snakeCase(String name) {
  final buffer = StringBuffer();
  for (int i = 0; i < name.length; i++) {
    final String c = name[i];
    final bool upper = c.toUpperCase() == c && c.toLowerCase() != c;
    if (upper && i > 0) {
      final String prev = name[i - 1];
      final bool prevUpper =
          prev.toUpperCase() == prev && prev.toLowerCase() != prev;
      final bool nextLower =
          i + 1 < name.length && name[i + 1].toUpperCase() != name[i + 1];
      if (!prevUpper || nextLower) buffer.write('_');
    }
    buffer.write(c.toLowerCase());
  }
  return buffer.toString();
}

String _pascalCase(String name) {
  if (name.isEmpty) return name;
  // handle snake_case and camelCase
  if (name.contains('_')) {
    return name
        .split('_')
        .where((p) => p.isNotEmpty)
        .map((p) => p[0].toUpperCase() + p.substring(1))
        .join();
  }
  return name[0].toUpperCase() + name.substring(1);
}

String _lowerCamel(String name) {
  if (name.isEmpty) return name;
  return name[0].toLowerCase() + name.substring(1);
}
