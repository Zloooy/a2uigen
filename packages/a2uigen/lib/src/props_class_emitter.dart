/// Turns one component schema map (a server-provided catalog's
/// `ComponentApi.schema`) into the complete, **import-free** Dart source of an
/// annotated props class file: the `@A2uiGenProps()` abstract class in the
/// primary-constructor shape plus one nested `@A2uiGenProps()` class per object /
/// array-of-object property. The build_runner mode (`PropsReader` →
/// `SchemaEmitter` → `CodeEmitter`) then generates the bindings from that file.
///
/// The source declares no imports: the annotation classes and the ref types must
/// be visible in the *host library* (`PropsReader` matches annotations
/// structurally and ref types by name). An enumerated property's enum class is
/// declared in the generated file itself.
///
/// [propsFromSchema] is the CLI's pure run function: `bin/props_from_schema.dart`
/// wraps it with the real file system; tests drive it through the
/// `read`/`write`/`stderr` callbacks. The one exception is the Dart route's
/// analyzer fold, which materialises the schema source in a temp directory
/// through `dart:io`.
///
/// ## Classification (the contract `test/a2uigen/props_class_emitter_test.dart` pins)
///
/// `SchemaIntrospector` classifies the properties (it accepts both the published
/// `$ref` spelling and the `commonTypesRef` marker identically); the CLI maps
/// each [PropKind] to the Dart spelling `PropsReader` reads back:
/// scalar→`String?`/`num?`/`bool?`; enumerated→an enum class declared in the
/// same file; stringList→`List<String>?`; writable→`@A2uiGenWritable() <scalar>?`;
/// singleChild→`@A2uiGenChild() A2uiGenNodeRef?`;
/// childList→`@A2uiGenChildList() List<A2uiGenNodeRef>?`;
/// action→`@A2uiGenAction() NodeAction?`; objectList→a nested `@A2uiGenProps()` class.
///
/// * `component`: skipped as a field — `SchemaEmitter._emitComponent` re-emits
///   the discriminator from `componentName`.
/// * `weight`: skipped *with* a comment — it is catalog-level and
///   `SchemaEmitter` appends it to every component map.
/// * [PropKind.unknown]: skipped with a `// skipped <name>: ...` comment, so a
///   schema the CLI cannot classify never fails the build.
/// * A bare `'type': 'object'` property is a *single* nested object
///   (`<Nested>? field` → [PropFieldKind.nestedProps]); an array with object
///   items is `List<<Nested>>` ([PropFieldKind.arrayOfNestedProps]). Nested
///   class name: `<Pascal(component)><Pascal(field)>`, declared in the same file.
/// * Writable recovery: a `Dynamic*` property is writable when its name is in
///   the `--writable` option, or its name is **`value`** and the component's
///   schema references the **`Checkable`** common type.
/// * Enum classes: `PropKind.enumerated` emits the field with type
///   `<Pascal(props class)><Pascal(field)>`, plus the `Choice` suffix unless the
///   name already ends in a vocabulary suffix (see [_enumTypeName]), and records
///   an enum-class declaration emitted beside the nested classes. Declarations
///   dedup by class name in [_EmitContext].
library;

import 'dart:convert';
import 'dart:io' as io;

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/constant/value.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/file_system/physical_file_system.dart';

import 'element_reader.dart';
import 'schema_eval.dart';
import 'schema_introspect.dart';

/// The `Checkable` common type whose presence makes a `value` property
/// two-way (the writable heuristic).
const String _kCheckable = 'Checkable';

/// The catalog-level `weight` property: dropped from the props class and
/// reported in a comment.
const String _kWeight = 'weight';

/// The property name the writable heuristic recovers on a `Checkable`-bearing
/// schema.
const String _kValue = 'value';

/// The `component` discriminator: skipped as a field, `SchemaEmitter` re-emits
/// it from `componentName`.
const String _kComponent = 'component';

/// Shared classifier instance, borrowed only for [_Introspector.commonTypeRef]
/// so the writable heuristic fires on exactly the wire spellings the classifier
/// understands.
final _Introspector _introspector = _Introspector();

/// [SchemaIntrospector] plus the one reading the CLI needs but the classifier
/// keeps private. The marker reading is *delegated* to the shared classifier:
/// running `classify` over a single-property map reveals the classifier's own
/// decision about the property's ref (both spellings).
class _Introspector extends SchemaIntrospector {
  const _Introspector();

  /// The common-type name the top-level property [name] of [schema]
  /// references (e.g. `DynamicBoolean`), or null when the property carries no
  /// common-type ref the classifier recognises.
  String? commonTypeRef(Map<String, Object?> schema, String name) {
    final Object? properties = schema['properties'];
    if (properties is! Map) return null;
    final Object? property = properties[name];
    if (property is! Map) return null;
    final String? ref = _refOf(property);
    if (ref == null) return null;
    try {
      // Confirm the classifier itself reads this ref: a recognised ref
      // classifies, an unknown one throws.
      classify(<String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{name: property},
      });
    } on FormatException {
      // Unknown common type: not a Dynamic* ref for heuristic purposes.
      return null;
    }
    return ref;
  }

  /// The common-type name [property] references, mirroring
  /// `SchemaIntrospector._commonTypeRef` (marker ?? `$ref`, both accepted).
  static String? _refOf(Map<Object?, Object?> property) {
    final Object? marker = property[kCommonTypesRef] ?? property[r'$ref'];
    if (marker is! String) return null;
    final int index = marker.lastIndexOf(r'/$defs/');
    if (index < 0) {
      return property.containsKey(kCommonTypesRef) ? marker : null;
    }
    return marker.substring(index + r'/$defs/'.length);
  }

  /// The common-type name the schema [map] itself references (marker ??
  /// `$ref`) — the reading [_referencesCheckable] applies to `allOf` members.
  String? refOfMap(Map<String, Object?> map) => _refOf(map);
}

/// Emits annotated `@A2uiGenProps()` class source for a component schema map.
class PropsClassEmitter {
  /// Creates an emitter.
  PropsClassEmitter();

  /// The complete, import-free Dart source of one generated props-class file for
  /// the component [componentName] with schema [schema].
  ///
  /// [writable] is the `--writable` name set: a `Dynamic*` property whose name is
  /// in it is emitted with `@A2uiGenWritable()`. [description], [allowedParents], and
  /// [allowedChildren] are emitted as a leading comment block recording the
  /// composition constraints for the human who writes the builder.
  String emitComponent({
    required String componentName,
    required Map<String, Object?> schema,
    Set<String> writable = const <String>{},
    String? description,
    List<String>? allowedParents,
    List<String>? allowedChildren,
  }) {
    final _EmitContext context = _EmitContext(componentName, writable, schema);
    final StringBuffer out = StringBuffer();
    out.writeln(
      _header(componentName, description, allowedParents, allowedChildren),
    );
    out.writeln();
    // The top-level props class is named `<Component>Props` (`Table` gives
    // `TableProps`); nested classes keep the `<Pascal(component)><Pascal(field)>`
    // spelling. A schema with no `properties` anywhere classifies to the empty set
    // and is emitted as an empty props class.
    _emitClass(
      out,
      context,
      '${componentName}Props',
      schema,
      base: componentName,
    );
    for (final _Nested nested in context.nested) {
      out.writeln();
      _emitClass(out, context, nested.className, nested.schema);
    }
    // The enum classes the enumerated fields reference, in discovery order,
    // emitted beside the nested props classes (the file is import-free).
    for (final _EnumDecl enumClass in context.enums) {
      out.writeln();
      _emitEnum(out, enumClass);
    }
    return out.toString();
  }

  // ---------------------------------------------------------------------------
  // Header
  // ---------------------------------------------------------------------------

  String _header(
    String componentName,
    String? description,
    List<String>? allowedParents,
    List<String>? allowedChildren,
  ) {
    final List<String> lines = <String>[
      '// GENERATED by a2uigen:props_from_schema — do not edit by hand.',
      '//',
      '// The host library provides the annotations (A2uiGenProps, A2uiGenProp,',
      '// A2uiGenWritable, A2uiGenChild, A2uiGenChildList, A2uiGenAction) and the',
      '// ref types (A2uiGenNodeRef, A2uiActionRef); this file declares no imports',
      '// and resolves beside them, declared by package:a2uigen_annotation',
      '// which also declares A2uiGenComponent.',
      '//',
      '// Component: $componentName',
    ];
    if (description != null) {
      lines.add('// Description: ${description.replaceAll('\n', ' ')}');
    }
    if (allowedParents != null) {
      lines.add('// allowedParents: ${allowedParents.join(', ')}');
    }
    if (allowedChildren != null) {
      lines.add('// allowedChildren: ${allowedChildren.join(', ')}');
    }
    return lines.join('\n');
  }

  // ---------------------------------------------------------------------------
  // One class
  // ---------------------------------------------------------------------------

  /// Emits the `@A2uiGenProps()` abstract class [className] for [schema], and records
  /// the nested classes [schema] needs on [context] (they are emitted after the
  /// current class). [base] is the component name nested classes are named from
  /// (`<Pascal(base)><Pascal(field)>`); when null, a nested class's own children
  /// keep the class's own name.
  void _emitClass(
    StringBuffer out,
    _EmitContext context,
    String className,
    Map<String, Object?> schema, {
    String? base,
  }) {
    final String nestedBase = base ?? className;
    // The branch that carries the `properties` to classify: [schema] itself
    // when it has them, or the first `allOf` member that does.
    final Map<String, Object?> classified = _ownBranch(schema);
    final List<PropSpec> specs = _classify(context, classified);

    // The writable heuristic reads the Checkable ref off the *component*
    // schema (for published input components, the allOf wrapper).
    final bool checkable =
        _referencesCheckable(schema) ||
        _referencesCheckable(context.componentSchema);
    final List<_Field> fields = <_Field>[];
    for (final PropSpec spec in specs) {
      if (spec.name == _kComponent) continue;
      if (spec.name == _kWeight) {
        fields.add(
          _Field.comment('// weight: omitted — re-added by SchemaEmitter.'),
        );
        continue;
      }
      if (spec.kind == PropKind.unknown) {
        fields.add(
          // The comment names the property by *kind* only: the property's own
          // name must never echo into the generated source.
          _Field.comment(
            '// skipped property: the CLI cannot classify this schema '
            'property (${_reasonOf(spec)}); promote it by hand.',
          ),
        );
        continue;
      }
      fields.add(
        _fieldOf(context, className, nestedBase, spec, classified, checkable),
      );
    }

    out.writeln('@A2uiGenProps()');
    if (fields.every((_Field field) => field.comment != null)) {
      // Nothing classifiable survived: an empty primary constructor keeps the
      // file valid Dart.
      out.writeln('abstract class $className() with _\$$className;');
      return;
    }
    out.writeln('abstract class $className({');
    for (final _Field field in fields) {
      if (field.comment case final String comment) {
        out.writeln('  $comment');
        continue;
      }
      // The trailing comma is load-bearing: without it the parameter list is
      // not valid Dart once a class carries more than one field.
      out.writeln('  ${field.declaration},');
    }
    out.writeln('}) with _\$$className;');
  }

  /// Emits the enum-class declaration [enumClass]: members `name('wire')` in
  /// schema order, a const constructor, the single `String wire` field, a `toJson`
  /// getter, and a `fromJson` switch with one arm per wire value plus the
  /// `_ => null` default. The arms are emitted from the *same* list as the
  /// constants, so they cannot drift; the shape is what `PropsReader`'s structural
  /// contract recognizes.
  void _emitEnum(StringBuffer out, _EnumDecl enumClass) {
    final List<String> names = _enumMemberNames(enumClass.wireValues);
    final List<String> members = <String>[
      for (int i = 0; i < names.length; i++)
        "  ${names[i]}('${_escape(enumClass.wireValues[i])}')",
    ];
    final List<String> arms = <String>[
      for (int i = 0; i < names.length; i++)
        "    '${_escape(enumClass.wireValues[i])}' => "
            '${enumClass.className}.${names[i]}',
    ];
    out.writeln('enum ${enumClass.className} {');
    // The constant list ends with `;` (the last member's separator is the
    // terminator, not a comma).
    out.writeln('${members.join(',\n')};');
    out.writeln();
    out.writeln('  const ${enumClass.className}(this.wire);');
    out.writeln('  final String wire;');
    out.writeln('  String toJson() => wire;');
    out.writeln();
    out.writeln(
      '  static ${enumClass.className}? fromJson(String? value) => '
      'switch (value) {',
    );
    out.writeln('${arms.join(',\n')},');
    out.writeln('    _ => null,');
    out.writeln('  };');
    out.writeln('}');
  }

  /// The classification of [classified] with one tolerance on top of
  /// `SchemaIntrospector`'s (the shared classifier stays unmodified): a property
  /// whose ref the classifier rejects — today only the catalog-level `weight`
  /// property — is recovered as the weight skip-with-comment instead of the
  /// [FormatException] failing the run. Any other unknown ref still throws. Each
  /// property is classified through a single-property map so one property can be
  /// recovered without losing the others.
  List<PropSpec> _classify(
    _EmitContext context,
    Map<String, Object?> classified,
  ) {
    final SchemaIntrospector introspector = SchemaIntrospector(
      writable: context.writable,
    );
    final Object? properties = classified['properties'];
    if (properties is! Map) return introspector.classify(classified);
    final Set<String> required = _requiredOf(classified);
    return <PropSpec>[
      for (final MapEntry<Object?, Object?> entry in properties.entries)
        if (entry.key != _kComponent)
          _specOf(introspector, entry.key! as String, entry.value, required),
    ];
  }

  /// The [PropSpec] for one property entry. A property whose classification throws
  /// is recovered as [PropKind.unknown] when its name is `weight` (see
  /// [_classify]) and rethrown otherwise. The single-property map carries the
  /// [required] names so [PropSpec.required] is not lost.
  PropSpec _specOf(
    SchemaIntrospector introspector,
    String name,
    Object? property,
    Set<String> required,
  ) {
    try {
      return introspector.classify(<String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{name: property},
        'required': <Object?>[...required],
      }).single;
    } on FormatException {
      if (name != _kWeight) rethrow;
      return PropSpec(name: name, kind: PropKind.unknown, required: false);
    }
  }

  /// The `required` names of [schema] (the same reading
  /// `SchemaIntrospector._requiredOf` performs: a list of strings).
  Set<String> _requiredOf(Map<String, Object?> schema) {
    if (schema['required'] case final List<Object?> names) {
      return <String>{
        for (final Object? name in names)
          if (name is String) name,
      };
    }
    return const <String>{};
  }

  /// The declaration (annotations + parameter) for one classifiable property.
  ///
  /// [className] is the props class [spec] belongs to (an enumerated field's enum
  /// class is derived from it, see [_enumTypeName]). [nestedBase] is the component
  /// name nested classes are named from (never the props class name). [classified]
  /// is the branch [spec] was classified from — the raw property maps the
  /// heuristic and the nested-object route read are looked up there.
  ///
  /// The parameter is always emitted nullable: the wire form of every
  /// `Dynamic*`/`Child`/`Action` property is a union that admits a binding or a
  /// call, so only *requiredness* is carried over. Each parameter also carries
  /// `@override` (before `required`/`final`): it implements the abstract getter the
  /// generated mixin declares.
  _Field _fieldOf(
    _EmitContext context,
    String className,
    String nestedBase,
    PropSpec spec,
    Map<String, Object?> classified,
    bool checkable,
  ) {
    final List<String> annotations = <String>[];
    final String type;

    // The writable heuristic (the test-pinned contract): the introspector reports
    // [PropKind.writable] only for names in the `--writable` set; a `Dynamic*`
    // property named `value` on a schema that references `Checkable` is two-way as
    // well. The property's own ref is read with the classifier's own reading so the
    // heuristic fires on every wire spelling it understands.
    final bool checkableValue =
        checkable &&
        spec.name == _kValue &&
        spec.kind != PropKind.unknown &&
        _isDynamicRef(_introspector.commonTypeRef(classified, spec.name));
    final bool writable = spec.kind == PropKind.writable || checkableValue;

    switch (spec.kind) {
      case PropKind.scalar:
        type = _scalarType(spec.scalar);
      case PropKind.writable:
        // A two-way field over a structural enum class (A2UIGEN_ISSUE #4):
        // the concrete union member carries the `enum` list, so the field is
        // typed with the enum class the CLI declares (like `enumerated`)
        // instead of the scalar its Dynamic* spelling suggests.
        if (spec.enumValues.isNotEmpty) {
          final String enumType = _enumTypeName(className, spec.name);
          context.recordEnum(enumType, spec.enumValues);
          type = enumType;
          break;
        }
        type = _scalarType(_dynamicScalar(spec, classified));
      case PropKind.enumerated:
        // The field's type is the enum class the CLI declares beside the
        // props classes (see [_enumTypeName]); member names are invented from
        // the schema's wire values (see [_enumMemberNames]).
        type = _enumTypeName(className, spec.name);
        context.recordEnum(type, spec.enumValues);
      case PropKind.stringList:
        type = 'List<String>';
      case PropKind.singleChild:
        // The decoder reads this with `raw.child(k)`, which returns the SDK's
        // `ComponentNode`.
        type = 'ComponentNode<ComponentImplementation>';
        annotations.add('@A2uiGenChild()');
      case PropKind.childList:
        type = 'List<ComponentNode<ComponentImplementation>>';
        annotations.add('@A2uiGenChildList()');
      case PropKind.action:
        // The decoder reads this with `raw.action(k)`, which returns the
        // SDK's `NodeAction` closure.
        type = 'NodeAction';
        annotations.add('@A2uiGenAction()');
      case PropKind.objectList:
        // `<Pascal(component)><Pascal(field)>` — `KitchenSink` + `rows` →
        // `KitchenSinkRows`. [nestedBase] is the component name, never the props
        // class name.
        final String nestedName = _nestedClassName(nestedBase, spec.name);
        context.recordNested(
          nestedName,
          _objectSchemaOf(
            classified,
            spec,
            _nestedDescriptions(classified, spec),
          ),
        );
        // The introspector wraps a bare `type: object` property into `objectList`;
        // the CLI's own decision (the test-pinned contract) is that the bare node
        // is a *single* nested object while an array of objects stays
        // `List<Nested>` — decided here from the raw node's `type`.
        final bool bareObject = _isBareObjectProperty(classified, spec.name);
        type = bareObject ? nestedName : 'List<$nestedName>';
      case PropKind.unknown:
        // Filtered by the caller (unless the Checkable `value` heuristic
        // recovered it as writable).
        type = 'Object';
    }
    if (writable) {
      annotations.insert(0, '@A2uiGenWritable()');
    }

    // `@A2uiGenProp` carries the description plus the typed contract data the
    // introspector discards; it sits after the marker annotations.
    if (_propAnnotation(spec, classified, _descriptionOf(classified, spec.name))
        case final String prop) {
      annotations.add(prop);
    }
    final String required = spec.required ? 'required ' : '';
    // A `@A2uiGenWritable()` parameter is a PLAIN constructor parameter: the
    // generated mixin supplies the getter/setter/canWrite trio, so it must
    // carry neither `final` nor `@override` (either would make it a field
    // formal and clash with the mixin). Every other parameter gets an
    // abstract getter in the generated mixin, so the parameter implements
    // it — `@override` keeps the host file lint-clean
    // (`annotate_overrides`).
    final List<String> parts = <String>[
      ...annotations,
      if (!writable) '@override',
      '$required'
          '${writable ? '' : 'final '}$type? ${spec.name}',
    ];
    return _Field(parts.join(' '));
  }

  /// The scalar type of a `Dynamic*` property: the introspector's
  /// [PropSpec.scalar] when it carries one, otherwise the concrete union
  /// member's `type`.
  ScalarType _dynamicScalar(PropSpec spec, Map<String, Object?> schema) {
    if (spec.scalar case final ScalarType scalar) return scalar;
    final Object? properties = schema['properties'];
    final Object? property = properties is Map ? properties[spec.name] : null;
    if (property is Map) {
      final Object? type = _concreteMember(property)?['type'];
      switch (type) {
        case 'boolean':
          return ScalarType.boolean;
        case 'number':
        case 'integer':
          return ScalarType.number;
      }
    }
    return ScalarType.string;
  }

  /// The concrete member of a `Dynamic*` union (the member without a
  /// common-type marker), or null.
  Map<String, Object?>? _concreteMember(Map<Object?, Object?> property) {
    for (final String keyword in const ['oneOf', 'anyOf']) {
      if (property[keyword] case final List<Object?> members) {
        for (final Object? member in members) {
          if (member is! Map) continue;
          final Map<String, Object?> map = _stringKeyed(member);
          if (_introspector.refOfMap(map) == null) return map;
        }
      }
    }
    return null;
  }

  String _scalarType(ScalarType? scalar) => switch (scalar) {
    ScalarType.boolean => 'bool',
    ScalarType.number => 'num',
    _ => 'String',
  };

  /// The `@A2uiGenProp(...)` call, or null when the property carries none of it.
  /// [description] comes from the raw schema map (see [_descriptionOf]);
  /// `defaultValue:` carries the schema `default` through the round-trip. The
  /// contract data the introspector discards is read back from the raw property map
  /// [classified] and emitted as the **typed** spellings: `format`, `type`,
  /// `minimum`, and a typed `oneOf` ref list.
  String? _propAnnotation(
    PropSpec spec,
    Map<String, Object?> classified,
    String? description,
  ) {
    final Map<Object?, Object?>? property = _propertyOf(classified, spec.name);
    final List<String> args = <String>[];
    if (description case final String text) {
      args.add("description: '${_escape(text)}'");
    }
    if (spec.defaultValue != null) {
      args.add('defaultValue: ${_dartLiteral(spec.defaultValue)}');
    }
    if (property?['minimum'] case final num minimum) {
      args.add('minimum: ${_numberLiteral(minimum)}');
    }
    if (property?['format'] case final String format) {
      if (_formatMember(format) case final String member) {
        args.add('format: A2uiGenFormat.$member');
      }
    }
    // The plain-scalar carrier: a plain-typed property (no common-type ref)
    // declares its JSON type as the typed scalar spelling.
    if (spec.kind == PropKind.scalar &&
        _introspector.refOfMap(_stringKeyed(property ?? const {})) == null) {
      final String? scalar = _scalarMemberOf(property?['type']);
      if (scalar != null) {
        args.add('type: A2uiGenScalar.$scalar');
      }
    }
    if (!spec.bindable) {
      if (_refMembers(property) case final List<Object?> members) {
        final List<String> spelled = <String>[];
        for (final Object? member in members) {
          if (member is! Map) continue;
          final Object? ref = member[r'$ref'];
          if (ref is! String) continue;
          spelled.add(_refSpelling(ref));
        }
        if (spelled.isNotEmpty) {
          args.add('oneOf: <A2uiGenRef>[${spelled.join(', ')}]');
        }
      }
    }
    if (spec.bindable) {
      args.add('bindable: true');
    }
    if (args.isEmpty) return null;
    return '@A2uiGenProp(${args.join(', ')})';
  }

  /// The `A2uiGenFormat` member an input schema's `format` string names
  /// (`'date-time'` → `dateTime`). An input format outside the vocabulary is
  /// not emitted.
  static String? _formatMember(String format) => switch (format) {
    'date-time' => 'dateTime',
    'email' => 'email',
    'uri' => 'uri',
    _ => null,
  };

  /// The `A2uiGenScalar` member a plain property `type` names, or null when the
  /// value is not one of the four JSON scalars.
  static String? _scalarMemberOf(Object? type) => switch (type) {
    'string' || 'number' || 'integer' || 'boolean' => type! as String,
    _ => null,
  };

  /// The `'$ref'` Dart literal for a ref target: the named constant spelling
  /// for the two published refs, `A2uiGenRef.def('...')` for every other target.
  static String _refSpelling(String target) => switch (target) {
    r'common_types.json#/$defs/DataBinding' => 'A2uiGenRef.dataBinding',
    r'common_types.json#/$defs/FunctionCall' => 'A2uiGenRef.functionCall',
    _ => "A2uiGenRef.def('${_escape(target)}')",
  };

  /// The Dart literal for a `minimum` value: `0` stays an int literal, `0.5`
  /// keeps its decimal point (the Dart literal must re-fold to the same num).
  static String _numberLiteral(num value) => value is int
      ? value.toString()
      : (value == value.roundToDouble()
            ? value.toStringAsFixed(1)
            : value.toString());

  /// The `oneOf` member list of the raw property map [property] that carries the
  /// published binding-or-call refs, or null when the property carries no such
  /// list. A list with any member other than the two published targets is the
  /// kind's own shape, not declared contract data, and yields null.
  List<Object?>? _refMembers(Map<Object?, Object?>? property) {
    if (property?['oneOf'] case final List<Object?> members) {
      if (members.isEmpty) return null;
      // Membership of the two published targets, not list purity, is the contract
      // (the openUrl.url shape spells the pair beside a concrete member).
      final Set<String> targets = <String>{};
      for (final Object? member in members) {
        if (member is! Map) return null;
        if (member[r'$ref'] case final String ref) targets.add(ref);
      }
      const Set<String> published = <String>{
        r'common_types.json#/$defs/DataBinding',
        r'common_types.json#/$defs/FunctionCall',
      };
      if (targets.containsAll(published)) {
        return members
            .where(
              (Object? member) =>
                  member is Map && published.contains(member[r'$ref']),
            )
            .toList();
      }
    }
    return null;
  }

  /// The `description` of the top-level property [name] of [schema], read from the
  /// raw property map (`PropSpec` carries no description field) and emitted
  /// verbatim as `@A2uiGenProp(description:)` (the test-pinned contract).
  String? _descriptionOf(Map<String, Object?> schema, String name) {
    final Object? description = _propertyOf(schema, name)?['description'];
    if (description is! String) return null;
    return description;
  }

  /// The raw property map of the top-level property [name] of [schema], or
  /// null.
  Map<Object?, Object?>? _propertyOf(Map<String, Object?> schema, String name) {
    if (schema['properties'] case final Map<Object?, Object?> properties) {
      if (properties[name] case final Map<Object?, Object?> property) {
        return property;
      }
    }
    return null;
  }

  /// The schema [schema] is classified from: itself when it carries
  /// `properties`, or the first `allOf` member that does (`classify` reads
  /// only `properties`, so an allOf wrapper would classify to zero fields).
  Map<String, Object?> _ownBranch(Map<String, Object?> schema) {
    if (schema['properties'] is Map) return schema;
    if (schema['allOf'] case final List<Object?> members) {
      for (final Object? member in members) {
        if (member is! Map) continue;
        final Map<String, Object?> keyed = _stringKeyed(member);
        if (keyed['properties'] is Map) return keyed;
      }
    }
    return schema;
  }

  /// Whether [property] references a `Dynamic*` common type (either the
  /// `commonTypesRef` marker or the published `$ref` spelling), the shape the
  /// writable heuristic applies to.
  bool _isDynamicRef(String? ref) => ref != null && ref.startsWith('Dynamic');

  // ---------------------------------------------------------------------------
  // Schema helpers
  // ---------------------------------------------------------------------------

  /// Whether [schema] references the `Checkable` common type through `allOf`,
  /// in either the `$ref` or the marker spelling.
  bool _referencesCheckable(Map<String, Object?> schema) {
    if (schema['allOf'] case final List<Object?> members) {
      for (final Object? member in members) {
        if (member is! Map) continue;
        if (_introspector.refOfMap(_stringKeyed(member)) == _kCheckable) {
          return true;
        }
      }
    }
    return false;
  }

  /// Whether the top-level property [name] of [schema] is a bare
  /// `'type': 'object'` node (as opposed to an array of objects). A bindable
  /// nested-props union (A2UIGEN_ISSUE #2) is bare too: its concrete member —
  /// the one without a `commonTypesRef`/`$ref` marker — is the object node.
  bool _isBareObjectProperty(Map<String, Object?> schema, String name) {
    if (schema['properties'] case final Map<Object?, Object?> properties) {
      if (properties[name] case final Map<Object?, Object?> property) {
        if (property['type'] == 'object') return true;
        for (final String keyword in const ['oneOf', 'anyOf', 'allOf']) {
          if (property[keyword] case final List<Object?> members) {
            for (final Object? member in members) {
              if (member is Map &&
                  !(member.containsKey('commonTypesRef') ||
                      member.containsKey(r'$ref')) &&
                  member['type'] == 'object') {
                return true;
              }
            }
          }
        }
      }
    }
    return false;
  }

  /// The object schema the array/object property [name] of [schema] was
  /// classified from (the bare node, the array's `items`, or — for a bindable
  /// union (A2UIGEN_ISSUE #2) — the concrete member's node or `items`).
  Map<String, Object?>? _objectPropertyOf(
    Map<String, Object?> schema,
    String name,
  ) {
    if (schema['properties'] case final Map<Object?, Object?> properties) {
      if (properties[name] case final Map<Object?, Object?> property) {
        if (property['type'] == 'object') return _stringKeyed(property);
        if (property['items'] case final Map<Object?, Object?> items) {
          return _stringKeyed(items);
        }
        // A bindable nested union: the concrete member (no marker) carries
        // the literal object shape.
        for (final String keyword in const ['oneOf', 'anyOf', 'allOf']) {
          if (property[keyword] case final List<Object?> members) {
            for (final Object? member in members) {
              if (member is! Map ||
                  member.containsKey('commonTypesRef') ||
                  member.containsKey(r'$ref')) {
                continue;
              }
              if (member['type'] == 'object') return _stringKeyed(member);
              if (member['items'] case final Map<Object?, Object?> items) {
                return _stringKeyed(items);
              }
            }
          }
        }
      }
    }
    return null;
  }

  /// The object schema a [PropKind.objectList] [spec] was classified from: the raw
  /// node when it is available (so nested fields keep their exact wire shape),
  /// otherwise rebuilt from the classified fields. [descriptions] carries the raw
  /// property descriptions `PropSpec` does not keep.
  Map<String, Object?> _objectSchemaOf(
    Map<String, Object?> schema,
    PropSpec spec,
    Map<String, String?> descriptions,
  ) {
    return _objectPropertyOf(schema, spec.name) ??
        _rebuiltObjectSchema(spec, descriptions);
  }

  /// The minimal `{properties, required}` map that reproduces [spec]'s
  /// classification when re-run through `SchemaIntrospector` (the fallback
  /// when the raw object node is not reachable).
  Map<String, Object?> _rebuiltObjectSchema(
    PropSpec spec,
    Map<String, String?> descriptions,
  ) {
    return <String, Object?>{
      'type': 'object',
      'properties': _rebuiltProperties(spec, descriptions),
      'required': <Object?>[
        for (final PropSpec field in spec.objectFields)
          if (field.required) field.name,
      ],
    };
  }

  /// The minimal property maps that reproduce [spec]'s classification when re-run
  /// through `SchemaIntrospector`: scalars and enums keep their `type`/`enum`/
  /// `default`, the rest keep their common-type marker, and object/array members
  /// recurse. A writable field keeps the `Dynamic*` marker so it stays on the
  /// writable route. [descriptions] re-attaches the raw schema descriptions the
  /// introspector discarded.
  Map<String, Object?> _rebuiltProperties(
    PropSpec spec,
    Map<String, String?> descriptions,
  ) {
    Map<String, Object?> withDescription(
      String name,
      Map<String, Object?> property,
    ) {
      if (descriptions[name] case final String description) {
        return <String, Object?>{...property, 'description': description};
      }
      return property;
    }

    final Map<String, Object?> properties = <String, Object?>{};
    for (final PropSpec field in spec.objectFields) {
      properties[field.name] = withDescription(field.name, switch (field.kind) {
        PropKind.enumerated => <String, Object?>{
          'type': 'string',
          'enum': <Object?>[...field.enumValues],
          if (field.defaultValue != null) 'default': field.defaultValue,
        },
        PropKind.scalar => <String, Object?>{
          'type': switch (field.scalar) {
            ScalarType.boolean => 'boolean',
            ScalarType.number => 'number',
            _ => 'string',
          },
          if (field.defaultValue != null) 'default': field.defaultValue,
        },
        PropKind.stringList => <String, Object?>{
          'type': 'array',
          'items': <String, Object?>{'type': 'string'},
        },
        // A two-way nested field: the Dynamic* marker keeps the re-classifier
        // on the writable route.
        PropKind.writable => <String, Object?>{
          ...commonTypesRef('DynamicValue'),
        },
        PropKind.singleChild => <String, Object?>{...commonTypesRef('Child')},
        PropKind.childList => <String, Object?>{...commonTypesRef('ChildList')},
        PropKind.action => <String, Object?>{...commonTypesRef('Action')},
        PropKind.objectList => <String, Object?>{
          'type': 'object',
          'properties': _rebuiltProperties(field, _descriptionsOf(spec, field)),
          'required': <Object?>[
            for (final PropSpec inner in field.objectFields)
              if (inner.required) inner.name,
          ],
        },
        PropKind.unknown => <String, Object?>{},
      });
    }
    return properties;
  }

  /// The raw descriptions of [spec]'s object fields, read from the raw
  /// property map of [schema].
  Map<String, String?> _nestedDescriptions(
    Map<String, Object?> schema,
    PropSpec spec,
  ) {
    return <String, String?>{
      for (final PropSpec field in spec.objectFields)
        field.name: _descriptionOf(
          _objectPropertyOf(schema, spec.name) ?? const <String, Object?>{},
          field.name,
        ),
    };
  }

  /// The raw descriptions of [field]'s object fields, read from the property
  /// maps [_rebuiltProperties] rebuilt (which already carry them).
  Map<String, String?> _descriptionsOf(PropSpec spec, PropSpec field) {
    final Map<String, String?> descriptions = <String, String?>{};
    for (final PropSpec inner in field.objectFields) {
      descriptions[inner.name] = _descriptionOf(
        _rebuiltObjectSchema(field, const <String, String?>{}),
        inner.name,
      );
    }
    return descriptions;
  }

  /// The human-readable reason a [PropKind.unknown] property was skipped.
  String _reasonOf(PropSpec spec) =>
      'opaque union, bare-object member, or array without items';
}

/// The state of one [PropsClassEmitter.emitComponent] run: the component name,
/// the writable set, and the nested/enum classes discovered while classifying.
class _EmitContext {
  _EmitContext(this.componentName, this.writable, this.componentSchema);

  final String componentName;
  final Set<String> writable;

  /// The schema [PropsClassEmitter.emitComponent] was given, *before* it was
  /// reduced to the branch that carries `properties` — the Checkable ref of a
  /// published input component lives on the allOf wrapper, so the writable
  /// heuristic reads it here.
  final Map<String, Object?> componentSchema;
  final List<_Nested> _nested = <_Nested>[];
  final List<_EnumDecl> _enums = <_EnumDecl>[];

  /// The nested classes to emit after the top-level class, in discovery order.
  List<_Nested> get nested => _nested;

  /// The enum classes to emit after the nested classes, in discovery order.
  List<_EnumDecl> get enums => _enums;

  /// Records that [className] must be declared (deduped by name).
  void recordNested(String className, Map<String, Object?> schema) {
    if (_nested.any((_Nested n) => n.className == className)) return;
    _nested.add(_Nested(className, schema));
  }

  /// Records that the enum class [className] must be declared with the wire values
  /// [wireValues] (deduped by class name; the *first* registration's value list
  /// wins, since a re-registered name is the same vocabulary).
  void recordEnum(String className, List<String> wireValues) {
    if (_enums.any((_EnumDecl e) => e.className == className)) return;
    _enums.add(_EnumDecl(className, wireValues));
  }
}

/// One nested `@A2uiGenProps()` class to declare in the same file.
class _Nested {
  _Nested(this.className, this.schema);

  final String className;
  final Map<String, Object?> schema;
}

/// One enum class to declare in the same file: its name and the schema's
/// ordered wire values (the members, the `wire` fields, and the `fromJson`
/// arms are all emitted from this one list, so they cannot drift).
class _EnumDecl {
  _EnumDecl(this.className, this.wireValues);

  final String className;
  final List<String> wireValues;
}

/// One emitted class member: a parameter declaration, or a comment line.
class _Field {
  _Field(this.declaration) : comment = null;

  _Field.comment(this.comment) : declaration = null;

  final String? declaration;
  final String? comment;
}

// -----------------------------------------------------------------------------
// The CLI run function
// -----------------------------------------------------------------------------

/// Runs the `props_from_schema` CLI: reads the component schema named by
/// `--schema`, and writes an annotated props class file per component into
/// `--out`.
///
/// Returns 0 on success and non-zero on any usage or input error, writing the
/// message through [stderr]. Reads and writes component files only through
/// [read]/[write] (testable in-process); the one exception is the analyzer's Dart
/// fold, which uses `dart:io` on a temp directory. That fold is async-only in
/// analyzer 14.7, so this run function is async too.
///
/// Options:
///
/// * `--schema <file.json|file.dart>` (required): a JSON file holding one
///   component schema map, or a catalog map whose `components` are folded per
///   component; or a Dart source file whose top-level const map / `ComponentApi`
///   variable folds to the same map as the JSON route.
/// * `--out <dir>` (required): the output directory; each component is written to
///   `<out>/<snake_case(component)>_props.dart` through [write].
/// * `--writable <name>[,<name>...]` (optional): property names forced writable.
/// * `--name <ComponentName>` (optional): overrides the component name when the
///   schema map itself carries none.
/// * `--help` / `-h`: prints the usage through [stderr] and returns 0.
Future<int> propsFromSchema(
  List<String> args, {
  required String Function(String path) read,
  required void Function(String path, String content) write,
  required void Function(String message) stderr,
}) async {
  final Map<String, String> options = <String, String>{};
  for (int i = 0; i < args.length; i++) {
    final String arg = args[i];
    if (!arg.startsWith('--')) {
      stderr('Unknown argument "$arg".\n\n$_usage');
      return 64;
    }
    final String name = arg.substring(2);
    if (name == 'help' || name == 'h') {
      stderr(_usage);
      return 0;
    }
    if (!_kOptionNames.contains(name)) {
      stderr('Unknown argument "$arg".\n\n$_usage');
      return 64;
    }
    if (i + 1 >= args.length) {
      stderr('Missing value for "$arg".\n\n$_usage');
      return 64;
    }
    options[name] = args[++i];
  }

  for (final String requiredOption in const <String>['schema', 'out']) {
    if (!options.containsKey(requiredOption)) {
      stderr('Missing required option "--$requiredOption".\n\n$_usage');
      return 64;
    }
  }

  final String schemaPath = options['schema']!;
  final String outDir = options['out']!;
  final Set<String> writable = options['writable'] == null
      ? const <String>{}
      : options['writable']!
            .split(',')
            .map((String name) => name.trim())
            .where((String name) => name.isNotEmpty)
            .toSet();

  final String source;
  try {
    source = read(schemaPath);
  } on Object catch (error) {
    stderr('Cannot read schema file "$schemaPath": $error');
    return 66;
  }

  final List<_ComponentInput> inputs;
  try {
    inputs = await _readInputs(
      schemaPath,
      source,
      nameOverride: options['name'],
    );
  } on FormatException catch (error) {
    stderr('${error.message} (from "$schemaPath")');
    return 66;
  } on Object catch (error) {
    // A fold that cannot even resolve is an input error too: name the path,
    // never crash.
    stderr('Cannot read the schema in "$schemaPath": $error');
    return 66;
  }
  if (inputs.isEmpty) {
    stderr('No component schema found in "$schemaPath".');
    return 66;
  }

  final PropsClassEmitter emitter = PropsClassEmitter();
  try {
    for (final _ComponentInput input in inputs) {
      final String content = emitter.emitComponent(
        componentName: input.name,
        schema: input.schema,
        writable: writable,
        description: input.description,
      );
      write(_join(outDir, '${_snakeCase(input.name)}_props.dart'), content);
    }
  } on Object catch (error) {
    // A schema shape the classifier rejects is an input error, not a crash.
    stderr('Cannot generate props classes from "$schemaPath": $error');
    return 66;
  }
  return 0;
}

/// The CLI's usage text, printed on any argument error.
const String _usage = '''
Usage: dart run a2uigen:props_from_schema --schema <file.json|file.dart> \\
    --out <dir> [--writable <name>[,<name>...]] [--name <ComponentName>]

Reads one component schema (a JSON map, a JSON catalog map whose "components"
are folded per component, or a Dart source file whose top-level const map /
ComponentApi variable folds to a schema map) and writes an annotated
@A2uiGenProps() class file per component into --out as
<snake_case(component)>_props.dart. The new build_runner mode then generates
the bindings from those files.''';

/// The options [propsFromSchema] accepts (besides `--help`).
const Set<String> _kOptionNames = <String>{'schema', 'out', 'writable', 'name'};

/// One component [propsFromSchema] was asked to generate: its name, schema
/// map, and optional description.
class _ComponentInput {
  _ComponentInput(this.name, this.schema, {this.description});

  final String name;
  final Map<String, Object?> schema;
  final String? description;
}

/// The components [source] holds, read through the [schemaPath]'s extension:
/// `.json` parses as JSON in-process, anything else folds as a Dart source
/// file (the analyzer fold is async-only in analyzer 14.7).
Future<List<_ComponentInput>> _readInputs(
  String schemaPath,
  String source, {
  String? nameOverride,
}) async {
  if (schemaPath.endsWith('.json')) {
    return _inputsFromJson(source, nameOverride);
  }
  return _inputsFromDart(source, nameOverride: nameOverride);
}

// -----------------------------------------------------------------------------
// The JSON route
// -----------------------------------------------------------------------------

List<_ComponentInput> _inputsFromJson(String source, String? nameOverride) {
  final Object? decoded;
  try {
    decoded = jsonDecode(source);
  } on FormatException catch (error) {
    throw FormatException('the file is not valid JSON: ${error.message}');
  }
  if (decoded is! Map) {
    throw FormatException(
      'the JSON is not an object (a component schema map '
      'or a catalog map with "components")',
    );
  }
  final Map<String, Object?> map = _stringKeyed(decoded);

  // A catalog map: fold each component, keyed by name.
  if (map['components'] case final List<Object?> components) {
    final List<_ComponentInput> inputs = <_ComponentInput>[];
    for (final Object? component in components) {
      if (component is! Map) continue;
      final Map<String, Object?> entry = _stringKeyed(component);
      final String? name =
          nameOverride ?? _componentNameOf(entry) ?? _stringOf(entry['name']);
      final Map<String, Object?>? schema = _schemaOf(entry);
      if (name == null || schema == null) continue;
      inputs.add(
        _ComponentInput(
          name,
          schema,
          description: _stringOf(entry['description']),
        ),
      );
    }
    if (inputs.isEmpty) {
      throw FormatException(
        'the catalog map holds no component with a "name" and a "schema"',
      );
    }
    return inputs;
  }

  // A bare component schema map (or a ComponentApi-shaped map).
  final String? name = nameOverride ?? _componentNameOf(map);
  final Map<String, Object?>? schema = _schemaOf(map);
  if (name == null || schema == null) {
    throw FormatException(
      'the JSON map is not a component schema: it has no "properties" '
      '(pass --name and a schema map, or a catalog map with "components")',
    );
  }
  return <_ComponentInput>[
    _ComponentInput(name, schema, description: _stringOf(map['description'])),
  ];
}

/// The component name a schema map carries: the `component` discriminator's
/// `const`, or the map's own `name` (a `ComponentApi`-shaped map).
String? _componentNameOf(Map<String, Object?> map) {
  if (map['properties'] case final Map<Object?, Object?> properties) {
    if (properties[_kComponent]
        case final Map<Object?, Object?> discriminator) {
      if (discriminator['const'] case final String name) return name;
    }
  }
  return _stringOf(map['name']);
}

/// The schema map [map] holds: itself when it is one, or its `schema` entry
/// (a `ComponentApi`-shaped map, or a catalog `components` entry).
Map<String, Object?>? _schemaOf(Map<String, Object?> map) {
  if (map['properties'] is Map || map['allOf'] is List) return map;
  if (map['schema'] case final Map<Object?, Object?> schema) {
    final Map<String, Object?> keyed = _stringKeyed(schema);
    if (keyed['properties'] is Map || keyed['allOf'] is List) return keyed;
  }
  return null;
}

String? _stringOf(Object? value) => value is String ? value : null;

// -----------------------------------------------------------------------------
// The Dart-source route (SchemaEvaluator fold)
// -----------------------------------------------------------------------------

/// The components the Dart [source] holds, produced by awaiting the analyzer
/// fold directly. Any failure (unresolvable source, unreachable SDK, nothing
/// foldable) is thrown so [propsFromSchema]'s handlers see it as an input
/// error rather than a crash.
Future<List<_ComponentInput>> _inputsFromDart(
  String source, {
  String? nameOverride,
}) {
  return _runFold(source, nameOverride);
}

/// Fold [source] with the analyzer and classify the folded maps into
/// [_ComponentInput] shapes. The fold itself stays in [_foldDartSource]; any
/// failure is rethrown so [propsFromSchema]'s handlers see it as an input
/// error rather than a crash.
Future<List<_ComponentInput>> _runFold(
  String source,
  String? nameOverride,
) async {
  final _FoldedSource folded = await _foldDartSource(source);
  if (folded.initializers.isEmpty) {
    throw FormatException(
      'the Dart source declares no top-level variable to fold into a schema '
      'map (a `const Map<String, Object?> <name> = {...}` or a ComponentApi '
      'variable is required)',
    );
  }

  final List<_ComponentInput> inputs = <_ComponentInput>[];
  for (final MapEntry<String, Expression> entry
      in folded.initializers.entries) {
    final Map<String, Object?>? foldedMap = SchemaEvaluator(
      ElementReader(),
      folded.library,
    ).tryEvaluate(entry.value);
    if (foldedMap == null) continue;
    // Normalise the analyzer's value objects to plain, JSON-representable
    // data *before* classification — the same shape the JSON route parses —
    // so the two routes classify identically.
    final Map<String, Object?>? plain = _plainMap(foldedMap);
    if (plain == null) continue;
    final _ComponentInput? input = _inputOfFoldedMap(plain, nameOverride);
    if (input != null) inputs.add(input);
  }
  if (inputs.isEmpty) {
    throw FormatException(
      'no top-level variable of the Dart source folds to a component schema '
      'map (a `const Map<String, Object?> <name> = {...}` or a ComponentApi '
      'variable is required)',
    );
  }
  return inputs;
}

/// [map] as plain, JSON-representable data: `SchemaEvaluator` folds a Dart
/// source through the analyzer, whose literal `const` maps come back with
/// analyzer `DartObject` values; normalising here keeps the folded map
/// identical to the JSON route's. Returns `null` when [map] holds a value the
/// JSON routes cannot express.
Map<String, Object?>? _plainMap(Map<String, Object?> map) {
  final Map<String, Object?> result = <String, Object?>{};
  for (final MapEntry<String, Object?> entry in map.entries) {
    final Object? plain = _plainValue(entry.value);
    if (plain == _notPlain) return null;
    result[entry.key] = plain;
  }
  return result;
}

/// The sentinel [_plainValue] returns for a value the JSON routes cannot
/// express.
const Object _notPlain = Object();

Object? _plainValue(Object? value) {
  if (value == null || value is String || value is bool || value is num) {
    return value;
  }
  // An analyzer constant value (the Dart fold route's shape): unwrap it to
  // plain JSON-like data.
  if (value is DartObject) return _plainDartObject(value);
  if (value is List) {
    final List<Object?> result = <Object?>[];
    for (final Object? element in value) {
      final Object? plain = _plainValue(element);
      if (plain == _notPlain) return _notPlain;
      result.add(plain);
    }
    return result;
  }
  if (value is Map) {
    final Map<String, Object?> result = <String, Object?>{};
    for (final MapEntry<Object?, Object?> entry in value.entries) {
      if (entry.key is! String) return _notPlain;
      final Object? plain = _plainValue(entry.value);
      if (plain == _notPlain) return _notPlain;
      result[entry.key! as String] = plain;
    }
    return result;
  }
  return _notPlain;
}

/// The plain JSON-like value an analyzer [object] holds, or [_notPlain].
/// Mirrors `schema_eval.dart`'s own `_valueFromObject` unwrapping order.
Object? _plainDartObject(DartObject object) {
  if (object.isNull) return null;
  if (object.toBoolValue() case final bool value) return value;
  if (object.toIntValue() case final int value) return value;
  if (object.toDoubleValue() case final double value) return value;
  if (object.toStringValue() case final String value) return value;
  final List<DartObject>? listValue = object.toListValue();
  if (listValue != null) {
    final List<Object?> result = <Object?>[];
    for (final DartObject? element in listValue) {
      if (element == null) return _notPlain;
      final Object? plain = _plainDartObject(element);
      if (plain == _notPlain) return _notPlain;
      result.add(plain);
    }
    return result;
  }
  if (object.toMapValue() case final Map<DartObject?, DartObject?> map) {
    final Map<String, Object?> result = <String, Object?>{};
    for (final MapEntry<DartObject?, DartObject?> entry in map.entries) {
      final String? key = entry.key?.toStringValue();
      if (key == null) return _notPlain;
      final Object? plain = entry.value == null
          ? null
          : _plainDartObject(entry.value!);
      if (plain == _notPlain) return _notPlain;
      result[key] = plain;
    }
    return result;
  }
  return _notPlain;
}

/// The [_ComponentInput] a folded map represents: a schema map, a
/// `ComponentApi`-shaped map (`{name:, schema:}`), or a catalog map.
_ComponentInput? _inputOfFoldedMap(
  Map<String, Object?> map,
  String? nameOverride,
) {
  final String? name = nameOverride ?? _componentNameOf(map);
  if (map['components'] case final List<Object?> components) {
    // A folded catalog: take the first component the override (or the map's
    // own naming) can name.
    for (final Object? component in components) {
      if (component is! Map) continue;
      final Map<String, Object?> entry = _stringKeyed(component);
      final String? componentName = nameOverride ?? _componentNameOf(entry);
      final Map<String, Object?>? schema = _schemaOf(entry);
      if (componentName != null && schema != null) {
        return _ComponentInput(componentName, schema);
      }
    }
    return null;
  }
  final Map<String, Object?>? schema = _schemaOf(map);
  if (name == null || schema == null) return null;
  return _ComponentInput(
    name,
    schema,
    description: _stringOf(map['description']),
  );
}

/// The top-level variable initializers of a folded Dart source, plus the
/// [LibraryElement] they were resolved in (the evaluator's scope).
class _FoldedSource {
  _FoldedSource(this.initializers, this.library);

  final Map<String, Expression> initializers;
  final LibraryElement library;
}

/// The top-level variable initializers of [source], resolved with the
/// analyzer, plus the [LibraryElement] they were resolved in (the evaluator's
/// scope). Follows the pattern `test/a2uigen/schema_eval_test.dart`
/// uses: resolve with the public [AnalysisContextCollection] over the
/// **physical** file system (an overlay on a memory provider yields an empty
/// AST), with the source materialised in a temp directory through `dart:io`.
Future<_FoldedSource> _foldDartSource(String source) async {
  final io.Directory temp = io.Directory.systemTemp.createTempSync(
    'a2ui_props_from_schema',
  );
  AnalysisContextCollection? collection;
  try {
    final io.File file = io.File('${temp.path}/synthetic.dart');
    file.writeAsStringSync(source);
    final String path = file.path;

    collection = AnalysisContextCollection(
      includedPaths: <String>[path],
      resourceProvider: PhysicalResourceProvider.INSTANCE,
      sdkPath: _dartSdkPath(),
    );
    final SomeResolvedLibraryResult some = await collection
        .contextFor(path)
        .currentSession
        .getResolvedLibrary(path);
    if (some is! ResolvedLibraryResult) {
      throw FormatException(
        'the Dart source could not be resolved (${some.runtimeType})',
      );
    }
    return _FoldedSource(<String, Expression>{
      for (final ResolvedUnitResult unit in some.units)
        for (final Declaration declaration in unit.unit.declarations)
          if (declaration is TopLevelVariableDeclaration)
            for (final VariableDeclaration variable
                in declaration.variables.variables)
              if (variable.initializer case final Expression initializer)
                variable.name.lexeme: initializer,
    }, some.element);
  } finally {
    // The context may still hold the temp directory open; release it before
    // deleting so the cleanup succeeds.
    await collection?.dispose();
    try {
      temp.deleteSync(recursive: true);
    } on Object {
      // Best effort: a leaked temp directory is not a CLI failure.
    }
  }
}

// -----------------------------------------------------------------------------
// Shared helpers
// -----------------------------------------------------------------------------

Map<String, Object?> _stringKeyed(Map<Object?, Object?> map) =>
    <String, Object?>{
      for (final MapEntry<Object?, Object?> entry in map.entries)
        if (entry.key is String) entry.key! as String: entry.value,
    };

String _escape(String value) => value
    .replaceAll(r'\', r'\\')
    .replaceAll("'", r"\'")
    .replaceAll(r'$', r'\$');

/// A JSON value as a Dart source literal (the `code_emitter.dart` convention).
String _dartLiteral(Object? value) {
  if (value == null) return 'null';
  if (value is bool || value is num) return '$value';
  if (value is String) return "'${_escape(value)}'";
  if (value is List) {
    if (value.isEmpty) return '<Object?>[]';
    return '<Object?>[${value.map(_dartLiteral).join(', ')}]';
  }
  if (value is Map) {
    if (value.isEmpty) return '<String, Object?>{}';
    final String body = value.entries
        .map(
          (MapEntry<Object?, Object?> entry) =>
              '${_dartLiteral(entry.key)}: ${_dartLiteral(entry.value)}',
        )
        .join(', ');
    return '<String, Object?>{$body}';
  }
  throw ArgumentError.value(value, 'value', 'not a JSON-representable value');
}

/// `Text` → `text`, `KitchenSink` → `kitchen_sink`, `HTTPServer` → `httpserver`.
String _snakeCase(String value) => value
    .replaceAllMapped(RegExp(r'(?<=[a-z0-9])(?=[A-Z])'), (Match match) => '_')
    .toLowerCase();

/// `Tabs` + `tabs` → `TabsTab`, `KitchenSink` + `rows` → `KitchenSinkRows`.
///
/// A field whose name equals the Pascal-case base would double it
/// (`TabsTabs`), so it takes the base plus the field's singular
/// (`Tabs` + `Tab`). Every other field is the plain concatenation.
String _nestedClassName(String base, String field) {
  final String pascalBase = _pascal(base);
  final String pascalField = _pascal(field);
  if (pascalBase.toLowerCase() == pascalField.toLowerCase()) {
    if (pascalField.toLowerCase().endsWith('s')) {
      // `Tabs` + `tabs` → `Tabs` + `Tab`: the base plus the field's singular.
      final String singular = pascalField.substring(0, pascalField.length - 1);
      return '$pascalBase$singular';
    }
    return pascalBase;
  }
  return '$pascalBase$pascalField';
}

/// The enum-class name for field [field] of the class named [className]:
/// `<Pascal(className)><Pascal(field)>`, plus the `Choice` suffix unless the
/// name already ends in a vocabulary suffix:
///
/// * the Pascal-case field ends in `Choice`/`Choices`: never double it;
/// * the class name ends in `Props` and the field word is a vocabulary word
///   (verbatim-safe per [_sanitize] and not in [_notAVocabulary]): the props
///   name already carries the component prefix, so the field word alone is
///   the suffix (`TextProps` + `variant` → `TextPropsVariant`).
///
/// A nested class name carries no `Props`, so the suffix is always appended
/// there (`OuterPanel` + `side` → `OuterPanelSideChoice`), as it is for a
/// non-vocabulary field word. Unlike [_nestedClassName] there is no collapse
/// for a field named like the base: `TabsProps` + `tabs` → `TabsPropsTabs`
/// stays distinct from the nested class `TabsTab`.
String _enumTypeName(String className, String field) {
  final String pascalField = _pascal(field);
  if (pascalField.endsWith('Choice') || pascalField.endsWith('Choices')) {
    return '${_pascal(className)}$pascalField';
  }
  if (className.endsWith('Props') &&
      _identifierSafe(pascalField) &&
      !_notAVocabulary(pascalField) &&
      !(_suffixedByComponent.contains(pascalField) &&
          className == '${pascalField}Props')) {
    return '${_pascal(className)}$pascalField';
  }
  return '${_pascal(className)}$pascalField'
      'Choice';
}

/// The field words whose enum class keeps the `Choice` suffix when the props
/// class is named after the same word (`AlignProps` + `align` →
/// `AlignPropsAlignChoice`): the class name would otherwise read as the
/// component's own name plus `Props` and nothing else.
const Set<String> _suffixedByComponent = <String>{'Align', 'Justify'};

/// Whether the Pascal-case field name [pascalField] names something that is
/// not an enum vocabulary in the published catalogs — today only `Mode`, whose
/// enum class takes the `Choice` suffix to stay distinct.
bool _notAVocabulary(String pascalField) => pascalField == 'Mode';

/// Whether [name] is used verbatim as an enum member name by [_sanitize].
bool _identifierSafe(String name) => _sanitize(name) == name;

/// The enum member names for the wire values [values]: [_sanitize] plus a
/// trailing `_` per collision with an earlier member.
List<String> _enumMemberNames(List<String> values) {
  final List<String> names = <String>[];
  final Set<String> seen = <String>{};
  for (final String value in values) {
    String name = _sanitize(value);
    while (seen.contains(name)) {
      name = '${name}_';
    }
    seen.add(name);
    names.add(name);
  }
  return names;
}

/// [value] as a legal, non-reserved Dart identifier (the `emitter.dart`
/// convention).
String _sanitize(String value) {
  String name = value.replaceAll(RegExp(r'[^A-Za-z0-9_]'), '_');
  if (name.isEmpty || RegExp(r'^[0-9]').hasMatch(name)) name = '_$name';
  const Set<String> reserved = <String>{
    // Reserved words and built-in type names that would collide with
    // `dart:core` members inside the emitted `enum` declaration.
    'abstract', 'as', 'assert', 'async', 'await', 'break', 'case', 'class',
    'const', 'continue', 'covariant', 'default', 'deferred', 'do', 'double',
    'dynamic', 'else', 'enum', 'export', 'extends', 'extension', 'external',
    'factory', 'false', 'final', 'finally', 'for', 'get', 'hide', 'if',
    'implements', 'import', 'in', 'int', 'interface', 'internal', 'is',
    'late', 'library', 'mixin', 'native', 'new', 'null', 'num', 'object',
    'on', 'operator', 'part', 'record', 'required', 'rethrow', 'return',
    'set', 'show', 'static', 'string', 'super', 'switch', 'sync', 'this',
    'throw', 'true', 'try', 'typedef', 'var', 'void', 'while', 'with',
    'yield',
  };
  if (reserved.contains(name)) name = '${name}_';
  return name;
}

String _pascal(String value) {
  final String cleaned = value.replaceAll(RegExp(r'[^A-Za-z0-9]+'), ' ').trim();
  if (cleaned.isEmpty) return value;
  return cleaned
      .split(' ')
      .map((String word) => word.isEmpty ? word : _upperFirst(word))
      .join();
}

String _upperFirst(String value) =>
    value.isEmpty ? value : value[0].toUpperCase() + value.substring(1);

/// Joins [dir] and [file] with a single `/` (the CLI's paths are test-pinned
/// strings, so this deliberately avoids `package:path`).
String _join(String dir, String file) =>
    dir.endsWith('/') ? '$dir$file' : '$dir/$file';

/// The Dart SDK root the analyzer reads. Under `flutter test` the resolved
/// executable is the engine's `flutter_tester`, so walk up to the Flutter root
/// and use its `bin/cache/dart-sdk` — the same walk
/// `test/a2uigen/synthetic_library.dart:dartSdkPath` performs.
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
