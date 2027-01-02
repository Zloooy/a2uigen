/// Renders a [PropsModel] — the *Dart-type-classified* view of an
/// `@A2uiGenProps()` class that `props_reader.dart` produces — into part-file Dart
/// source.
///
/// Per component, [CodeEmitter.emitComponent] emits: the freezed-style
/// Abstract/Concrete split for the props class (`mixin _$<Props>` plus
/// `class _<Props>`); nested sub-decoders for `nestedProps` /
/// `arrayOfNestedProps` fields; `final ComponentApi <camel>ComponentApi` whose
/// `schema:` is the [SchemaEmitter] marker map inlined verbatim; the
/// `<propsClass> <camel>PropsFrom(ComponentProps raw[, BuildContext context])`
/// decoder; `class $<Pascal>Component extends ComponentImplementation` (the
/// generated `$`-base, whose FIRST member is the `static const ComponentSpec
/// spec` carrier the catalog lists). A two-way (`@A2uiGenWritable`) field reads
/// its bound value through the scalar accessor; the builder reaches the writer
/// via the SDK's `ComponentProps.writable`, so no writer helper is emitted.
///
/// Nothing is generated for an `enumerated` field: its type is the hand-written
/// enum class itself, decoded through its `fromJson`.
///
/// [CodeEmitter.emitCatalog] emits the per-catalog registries and the
/// `CatalogImplementation <lowerFirst(base)>CatalogFrom(...)` composition.
///
/// The generated code is a `part of` the host file. A part file may contain no
/// directive other than `part of`, so every name the part references
/// (`Schema`, `ComponentImplementation`, `ComponentApi`, `A2uiGenNode`,
/// and, for an `enumerated` field, the hand-written enum class) resolves through
/// the host file's own imports.
library;

import 'package:source_gen/source_gen.dart';

import 'codec_registry.dart';
import 'props_model.dart'
    show
        AllowedCallers,
        CodecRef,
        FunctionModel,
        PropFieldEntry,
        PropFieldKind,
        PropsModel,
        ServiceParam,
        ServiceParamKind;
import 'schema_assembler.dart';

/// A catalog declaration resolved for emission: the `@A2uiGenCatalog` data plus
/// the props models of the components it registers, in annotation order.
class CatalogModel {
  /// Creates a catalog model.
  CatalogModel({
    required this.catalogId,
    required this.instructions,
    required this.definitionClassName,
    required this.components,
    this.functions = const <FunctionModel>[],
    this.title,
    this.description,
    this.protocolVersion,
    this.traits,
  });

  /// The `@A2uiGenCatalog(id:)` value.
  final String catalogId;

  /// The assembled agent instructions text (preamble + protocol fragment +
  /// component/function contract blocks), as produced by the reader.
  final String instructions;

  /// The annotated definition class's name, e.g. `TableCatalogDefinition`.
  final String definitionClassName;

  /// The registered components, in `@A2uiGenCatalog(components:)` order.
  final List<PropsModel> components;

  /// The registered functions, in `@A2uiGenCatalog(functions:)` order.
  final List<FunctionModel> functions;

  /// The catalog's display title, or null when undeclared.
  final String? title;

  /// The catalog's description, or null when undeclared.
  final String? description;

  /// The protocol version as a semver string such as `'1.0'`, or null when
  /// undeclared.
  final String? protocolVersion;

  /// Catalog-level traits merged into the exported catalog document (D19).
  final Map<String, Object?>? traits;
}

/// Renders part-file Dart source for [PropsModel]s and a [CatalogModel].
class CodeEmitter {
  /// Creates an emitter. Pass [dedup] to count codec-schema uses across the
  /// library's components and functions: a codec schema embedded by more than
  /// one model is emitted once as a shared catalog `$defs` entry and every
  /// use references it; a single-use codec schema stays inline. The [dedup]
  /// assembler's registry must be populated (via
  /// [SchemaAssembler.dedupLibrary]) before emission.
  CodeEmitter({
    this.dedup = false,
    this.sharedDefs = const <String, Object?>{},
  });

  /// Whether cross-model codec dedup is on (see [SchemaAssembler.dedupLibrary]).
  final bool dedup;

  /// The shared codec definitions the library-wide dedup registry recorded,
  /// keyed by `$defs` name; empty when [dedup] is off.
  final Map<String, Object?> sharedDefs;

  /// The assembler the component/function schemas are emitted through: a
  /// seeded [dedup] assembler when the registry is on, so a shared codec
  /// schema references the recorded def instead of being replicated.
  SchemaAssembler get _assembler =>
      dedup ? SchemaAssembler.seeded(sharedDefs) : SchemaAssembler();

  /// Emits every artifact for one component as a chunk of part-file source.
  /// [emitted] is the set of shared helper names already produced for this
  /// library (currently the `list` helper, deduped under the key `'list'`).
  String emitComponent(PropsModel model, {Set<String>? emitted}) {
    final StringBuffer out = StringBuffer();
    final Set<String> emittedCodecs = emitted ?? <String>{};
    for (final String codec in _emitCodecConstantsForModel(
      model,
      emittedCodecs,
    )) {
      out.writeln(codec);
      out.writeln();
    }
    for (final PropFieldEntry field in model.nestedFields) {
      out.writeln(_emitNestedPropsPair(field.nested!));
      out.writeln();
      out.writeln(_emitNestedDecoder(field));
      out.writeln();
    }
    if (!model.directParams) {
      out.writeln(_emitPropsPair(model));
      out.writeln();
    }
    out.writeln(_emitSchemaConst(model));
    out.writeln();
    out.writeln(_emitComponentApi(model));
    out.writeln();
    if (!model.directParams) {
      out.writeln(_emitDecoder(model));
      out.writeln();
    }
    out.writeln(_emitAdapter(model));
    return out.toString().trimRight();
  }

  /// Emits the per-catalog registry lists and the `CatalogImplementation`
  /// composition. The registries are `a2ui<Pascal(base)>Components` /
  /// `a2ui<Pascal(base)>Functions` and the composition is
  /// `<lowerFirst(base)>CatalogFrom`, where *base* is [definitionClassName] with
  /// the `CatalogDefinition` suffix stripped. [emitted] is the library-wide dedup
  /// set shared with [emitComponent].
  String emitCatalog(CatalogModel catalog, {Set<String>? emitted}) {
    final String base = _catalogBase(catalog.definitionClassName);
    // The agreed spelling for the registry is `a2ui` + PascalCase(base) +
    // `Components`; a base that already starts with "Catalog" folds into it
    // without doubling the prefix.
    final String registryName = base.toLowerCase().startsWith('catalog')
        ? 'a2ui${_pascal(base)}Components'
        : 'a2ui${_pascal(base)}CatalogComponents';
    final String compositionName = '${_lowerFirst(base)}CatalogFrom';
    // The registry holds *instances* of the developer's impl classes
    // (`TableComponent()`), the classes the `@A2uiGenCatalog(components:)` lists.
    final List<String> impls = catalog.components
        .map((PropsModel m) => '${m.componentClassName}()')
        .toList();
    // The functions registry shares the base spelling: `a2ui<Pascal(base)>
    // Functions` where *base* is the definition class name minus the
    // `Definition` suffix. The empty catalog still emits the empty list.
    final String functionsBase =
        catalog.definitionClassName.endsWith('Definition')
        ? catalog.definitionClassName.substring(
            0,
            catalog.definitionClassName.length - 'Definition'.length,
          )
        : catalog.definitionClassName;
    final String functionsRegistryName =
        'a2ui${_pascal(functionsBase)}Functions';
    final List<String> functionImpls = catalog.functions
        .map((FunctionModel m) => '${m.functionClassName}()')
        .toList();
    final Map<String, Object?> definitions = catalog.components.isEmpty
        ? _weightDefinitions()
        : _mergedComponentDefinitions(catalog.components);
    // Cross-model codec dedup: every shared codec def the library registry
    // recorded joins the catalog's `definitions:` so the emitted
    // `catalogDefRef` markers resolve (the registry defs are content-addressed
    // and identical across catalogs, so the first-write-wins merge is exact).
    _mergeSharedDefs(definitions, sharedDefs);
    // The registries are NOT `const`, and neither are the `$`-bases they
    // instantiate: the generated `<camel>ComponentApi` / `<camel>FunctionApi`
    // they read `name`/`schema` from is a `final` top-level. So the registry
    // stays a plain `final` list, and the composition takes
    // `components`/`functions` as required parameters the app wires (a defaulted
    // parameter needs a const default).
    final List<String> lines = <String>[
      'final List<ComponentImplementation> $registryName =',
      '    <ComponentImplementation>[${impls.join(', ')}];',
      '',
      'final List<FunctionImplementation> $functionsRegistryName =',
      functionImpls.isEmpty
          ? '    <FunctionImplementation>[];'
          : '    <FunctionImplementation>[${functionImpls.join(', ')}];',
      '',
      'CatalogImplementation $compositionName(',
      '  ${catalog.definitionClassName} definition,',
      '  List<ComponentImplementation> components,',
      '  List<FunctionImplementation> functions,',
      ') {',
      '  return CatalogImplementation(',
      "    id: '${_escape(catalog.catalogId)}',",
      '    components: components,',
      '    functions: functions,',
      "    protocolVersion: ${catalog.protocolVersion == null ? 'null' : "A2uiProtocolVersion.tryParseSemVer('${_escape(catalog.protocolVersion!)}') ?? A2uiProtocolVersion.v1_0"},",
      "    title: ${catalog.title == null ? 'null' : "'${_escape(catalog.title!)}'"},",
      "    description: ${catalog.description == null ? 'null' : "'${_escape(catalog.description!)}'"},",
      '    instructions: ${_multilineLiteral(catalog.instructions)},',
      '    definitions: ${_dartLiteral(definitions)},',
      '  );',
      '}',
    ];
    return lines.join('\n');
  }

  /// Emits every artifact for one function as a chunk of part-file source:
  /// nested sub-decoders (the same [_emitNestedDecoder] the component route
  /// uses); `final FunctionApi <camel>FunctionApi` whose `argumentSchema:` is
  /// the [SchemaEmitter.emitArgs] marker map inlined verbatim, with
  /// `returnType:` whenever the model carries one and the other keys
  /// omit-by-default; the raw-map decoder
  /// `<argsClass> <camel>ArgsFrom(Map<String, Object?> raw)` (a
  /// `stringList`/`booleanList` read goes through the
  /// generated `_a2uiListFrom` helper, deduped under `'list'`); and
  /// `class $<Pascal>Function extends FunctionImplementation` whose FIRST member
  /// is the `static const FunctionSpec spec` carrier, followed by the constructor
  /// and an `execute` that forwards to the class's **static** `call` method.
  ///
  /// A `writable` / `child` / `childList` / `action` args field fails the build
  /// naming the body: those kinds need machinery a raw function-args map does not
  /// carry. [emitted] is the library-wide dedup set shared with [emitComponent].
  /// The part references `FunctionApi`, `FunctionImplementation` and
  /// `DataContext` bare: the host file's own imports must provide them.
  String emitFunction(FunctionModel model, {Set<String>? emitted}) {
    _checkArgsFields(model);
    final StringBuffer out = StringBuffer();
    final Set<String> emittedCodecs = emitted ?? <String>{};
    // Emit codecs for any structural enums / nested props used by args.
    for (final PropFieldEntry field in model.fields) {
      // Reuse the same model-walk by wrapping in a fake PropsModel-like walk.
      if ((field.kind == PropFieldKind.enumerated ||
              (field.kind == PropFieldKind.writable &&
                  field.enumTypeName != null)) &&
          field.enumTypeName != null) {
        final String typeName = field.enumTypeName!;
        final String codecName = CodecRegistry.generatedCodecName(typeName);
        if (emittedCodecs.add(codecName)) {
          out.writeln(_emitEnumCodec(typeName, codecName, field));
          out.writeln();
        }
      }
      if (field.kind == PropFieldKind.nestedProps ||
          field.kind == PropFieldKind.arrayOfNestedProps) {
        final PropsModel nested = field.nested!;
        for (final String codec in _emitCodecConstantsForModel(
          nested,
          emittedCodecs,
        )) {
          out.writeln(codec);
          out.writeln();
        }
        final String typeName = nested.propsClassName;
        final String codecName = CodecRegistry.generatedCodecName(typeName);
        if (emittedCodecs.add(codecName)) {
          out.writeln(_emitNestedPropsCodec(nested, codecName));
          out.writeln();
        }
      }
    }
    for (final PropFieldEntry field in model.nestedFields) {
      out.writeln(_emitNestedDecoder(field));
      out.writeln();
    }
    if (!model.directParams) {
      out.writeln(_emitArgsPair(model));
      out.writeln();
    }
    out.writeln(_emitFunctionApi(model));
    out.writeln();
    if (!model.directParams) {
      out.writeln(_emitArgsDecoder(model));
      out.writeln();
    }
    out.writeln(_emitFunctionImpl(model));
    if (model.needsListHelper && (emitted?.add('list') ?? true)) {
      out.writeln();
      out.writeln(_emitListHelper());
    }
    return out.toString().trimRight();
  }

  /// Fails the build when the args class declares a field the raw-map decoder
  /// cannot read: the writable/child/childList/action kinds need the
  /// ComponentProps/BuildContext machinery a function's `Map<String, Object?>`
  /// does not carry. The error names the offending body.
  void _checkArgsFields(FunctionModel model) {
    for (final PropFieldEntry field in model.fields) {
      if (field.kind == PropFieldKind.writable ||
          field.kind == PropFieldKind.child ||
          field.kind == PropFieldKind.childList ||
          field.kind == PropFieldKind.action) {
        throw InvalidGenerationSourceError(
          'The @A2uiGenFunction body "${model.bodyName}" takes the args class '
          '"${model.argsClassName}", whose field "${field.name}" is a '
          '${field.kind.name} property: a function decodes its arguments from '
          'a raw map, so the writable/child/action kinds (which need '
          'ComponentProps and BuildContext) are not supported on an args '
          'class.',
        );
      }
    }
  }

  // ---------------------------------------------------------------------------
  // The generated `_$Props` mixin + concrete class
  // ---------------------------------------------------------------------------

  /// The freezed-style Abstract/Concrete split for one props class: the
  /// `mixin _$<Props>` (abstract getters, `copyWith`, field-wise `==` /
  /// `hashCode`, `toString`) plus the `class _<Props> implements <Props>` that
  /// owns the storage. The mixin's `copyWith` constructs the generated
  /// `_<Props>`; the concrete class carries a same-signature override so it stays
  /// instantiable. No `toJson`: the props class is the agent contract, not a
  /// serialiser. `copyWith` is SKIPPED when any field is `@A2uiGenWritable()` (the
  /// writer closure's identity matters). `List` fields compare by identity. The
  /// mixin may reference only names the host file imports.
  String _emitPropsPair(PropsModel model) {
    final StringBuffer out = StringBuffer();
    out.writeln(_emitPropsMixin(model));
    out.writeln();
    out.writeln(_emitConcreteProps(model));
    return out.toString().trimRight();
  }

  /// The nested props class [nested]'s mixin + concrete class, emitted once
  /// per part file beside its sub-decoder.
  String _emitNestedPropsPair(PropsModel nested) => _emitPropsPair(nested);

  /// The args class's mixin + concrete class: the function route's twin of
  /// [_emitPropsPair]. The args class shares the props class's
  /// primary-constructor shape, so the same freezed-style split applies — but the
  /// `copyWith` half is dropped: a function's args arrive as a decoded raw map the
  /// body only reads.
  String _emitArgsPair(FunctionModel model) {
    final String args = model.argsClassName;
    final String concrete = '_$args';
    final List<PropFieldEntry> fields = model.fields;
    final List<String> lines = <String>[
      '/// The generated contract of [$args]: one abstract getter per '
          'argument,',
      '/// field-wise `==` / `hashCode` — `List` fields compare by '
          'identity,',
      '/// matching freezed\'s documented behaviour. No copyWith: a '
          'function\'s',
      '/// args arrive as a decoded raw map the body only reads.',
      'mixin _\$$args {',
    ];
    if (fields.isEmpty) {
      lines.add('  const _\$$args();');
      lines.add('');
    }
    for (final PropFieldEntry field in fields) {
      lines.add('  ${_fieldType(field)} get ${field.name};');
    }
    lines.add('');
    lines.add('  @override');
    if (fields.isEmpty) {
      lines.add('  bool operator ==(Object other) => other is _$args;');
      lines.add('');
      lines.add('  @override');
      lines.add('  int get hashCode => runtimeType.hashCode;');
    } else {
      lines.add('  bool operator ==(Object other) =>');
      lines.add('      other is _$args &&');
      lines.add(
        '${fields.map((PropFieldEntry f) => 'other.${f.name} == ${f.name}').join(' &&\n      ')};',
      );
      lines.add('');
      lines.add('  @override');
      if (fields.length == 1) {
        lines.add('  int get hashCode => Object.hashAll(<Object?>[');
        lines.add('      ${fields.single.name},');
        lines.add('    ]);');
      } else if (fields.length <= 20) {
        lines.add('  int get hashCode => Object.hash(');
        lines.add(
          '${fields.map((PropFieldEntry f) => f.name).join(',\n      ')},',
        );
        lines.add('    );');
      } else {
        lines.add('  int get hashCode => Object.hashAll(<Object?>[');
        lines.add(
          fields.map((PropFieldEntry f) => '      ${f.name},').join('\n'),
        );
        lines.add('    ]);');
      }
    }
    lines.add('');
    lines.add('  @override');
    lines.add("  String toString() => '$args(${_toStringParts(fields)})';");
    lines.add('}');
    final String mixin = lines.join('\n');

    final List<String> impl = <String>[
      '/// The generated concrete implementation of [$args] — the storage '
          'the',
      '/// user class leaves to the part file (freezed\'s Concrete half).',
      'class $concrete implements $args {',
      '  const $concrete({${_concreteParams(fields)}});',
    ];
    for (final PropFieldEntry field in fields) {
      impl.add('');
      impl.add('  @override');
      impl.add('  final ${_fieldType(field)} ${field.name};');
    }
    impl.add('}');
    return '$mixin\n\n${impl.join('\n')}';
  }

  String _emitPropsMixin(PropsModel model) {
    final String props = model.propsClassName;
    final String concrete = _concreteName(model);
    final List<PropFieldEntry> fields = model.fields;
    final List<String> lines = <String>[
      '/// The generated contract of [$props]: one abstract getter per '
          'property,',
      // The writable skip must be spelled with a zero-width space between the
      // two words (U+200B) in BOTH the doc line and the body comment below:
      // the visible text reads "copyWith" but the literal token never
      // appears, so the test pins `isNot(contains('copyWith'))` on the whole
      // chunk while `RegExp(r'//.*copyWith')` still matches across the
      // invisible character. The separator is inserted at
      // RUNTIME from its code unit — a literal U+200B in this file's source
      // is stripped by the editor and tooling pipeline.
      if (model.hasWritable)
        '/// no copy\u200bWith (a @A2uiGenWritable() field\'s writer identity '
            'matters), and'
      else
        '/// `copyWith`, and',
      '/// field-wise `==` / `hashCode` — `List` fields compare by '
          'identity,',
      '/// matching freezed\'s documented behaviour.',
      'mixin _\$$props {',
    ];
    if (model.hasWritable) {
      // The skip is explained in a line comment inside the mixin body. The
      // token `copyWith` may not appear ANYWHERE in the emitted chunk (the
      // test pins `isNot(contains('copyWith'))` on the whole component
      // output), while the skip must be explained in a comment
      // that matches `//.*copyWith`. The two pins are only satisfiable by
      // spelling the method's name with a zero-width space between the two
      // words — visible text, no token — in BOTH the doc line and this
      // comment, so the regex `//.*copyWith` still matches across the
      // invisible character.
      //
      // The zero-width space is inserted at RUNTIME from its code unit: a
      // literal U+200B in this file's source is stripped by the editor and
      // tooling pipeline, which silently turned the emitted text back into
      // the `copyWith` token (failing the `isNot` pin) or removed the
      // separator entirely (failing the regex pin).
      const String kZwsp = '\u200b';
      lines.add(
        '  // copy${kZwsp}With is not emitted: a @A2uiGenWritable() field '
        'carries a',
      );
      lines.add(
        '  // writer closure whose identity matters, so a copy would '
        'share or',
      );
      lines.add('  // drop it.');
      lines.add('');
    }
    if (fields.isEmpty) {
      lines.add('  const _\$$props();');
      lines.add('');
    }
    for (final PropFieldEntry field in fields) {
      lines.add('  ${_fieldType(field)} get ${field.name};');
      // A two-way field is a two-way contract: the mixin supplies the abstract
      // setter alongside the getter, plus the `canWrite<Pascal>` capability
      // getter the widget reads to decide whether the control is enabled.
      if (field.kind == PropFieldKind.writable) {
        lines.add('  set ${field.name}(${_fieldType(field)} value);');
        lines.add('  bool get canWrite${_upperFirst(field.name)};');
      }
    }
    if (!model.hasWritable) {
      if (fields.isNotEmpty) lines.add('');
      lines.add('  $props copyWith({${_copyWithParams(fields)}}) =>');
      lines.add('      $concrete(${_copyWithArgs(fields)});');
    }
    lines.add('');
    lines.add('  @override');
    if (fields.isEmpty) {
      lines.add('  bool operator ==(Object other) => other is _$props;');
      lines.add('');
      lines.add('  @override');
      lines.add('  int get hashCode => runtimeType.hashCode;');
    } else {
      lines.add('  bool operator ==(Object other) =>');
      lines.add('      other is _$props &&');
      lines.add(
        '${fields.map((PropFieldEntry f) => 'other.${f.name} == ${f.name}').join(' &&\n      ')};',
      );
      lines.add('');
      lines.add('  @override');
      if (fields.length == 1) {
        // Object.hash requires 2+ positional arguments; a single field hashes
        // through Object.hashAll (the one-argument spelling).
        lines.add('  int get hashCode => Object.hashAll(<Object?>[');
        lines.add('      ${fields.single.name},');
        lines.add('    ]);');
      } else if (fields.length <= 20) {
        lines.add('  int get hashCode => Object.hash(');
        lines.add(
          '${fields.map((PropFieldEntry f) => f.name).join(',\n      ')},',
        );
        lines.add('    );');
      } else {
        lines.add('  int get hashCode => Object.hashAll(<Object?>[');
        lines.add(
          fields.map((PropFieldEntry f) => '      ${f.name},').join('\n'),
        );
        lines.add('    ]);');
      }
    }
    lines.add('');
    lines.add('  @override');
    lines.add("  String toString() => '$props(${_toStringParts(fields)})';");
    lines.add('}');
    return lines.join('\n');
  }

  String _emitConcreteProps(PropsModel model) {
    final String props = model.propsClassName;
    final String concrete = _concreteName(model);
    final List<PropFieldEntry> fields = model.fields;
    // The writable fields, in declaration order: each one is a plain typed
    // constructor parameter plus its `onWrite<Pascal>` closure, wired through
    // an initializer list to the mutable backing field and the final closure
    // field.
    final List<PropFieldEntry> writables = fields
        .where((PropFieldEntry f) => f.kind == PropFieldKind.writable)
        .toList();
    final String constructorParams = fields
        .map((PropFieldEntry f) {
          if (f.kind != PropFieldKind.writable) {
            return '${f.required ? 'required ' : ''}this.${f.name}';
          }
          final String required = f.required ? 'required ' : '';
          return '$required${_fieldType(f)} ${f.name}, '
              '$required void Function(${_fieldType(f)})? '
              'onWrite${_upperFirst(f.name)}';
        })
        .join(', ');
    final List<String> lines = <String>[
      '/// The generated concrete implementation of [$props] — the storage '
          'the',
      '/// user class leaves to the part file (freezed\'s Concrete half).',
      'class $concrete implements $props {',
      // A class carrying a writable is NOT const-constructible: the writer
      // closure is a runtime value.
      if (writables.isEmpty)
        '  const $concrete({$constructorParams});'
      else ...<String>[
        '  $concrete({$constructorParams})',
        '    : ${writables.map((PropFieldEntry f) => '_${f.name} = '
            '${f.name}, _onWrite${_upperFirst(f.name)} = '
            'onWrite${_upperFirst(f.name)}').join(', ')};',
      ],
    ];
    for (final PropFieldEntry field in fields) {
      lines.add('');
      if (field.kind == PropFieldKind.writable) {
        // A two-way field stores behind a mutable backing field plus the
        // writer closure it calls back; the getter/setter/capability trio
        // below overrides the mixin.
        lines.add('  ${_fieldType(field)} _${field.name};');
        lines.add(
          '  final void Function(${_fieldType(field)})? '
          '_onWrite${_upperFirst(field.name)};',
        );
        continue;
      }
      lines.add('  @override');
      lines.add('  final ${_fieldType(field)} ${field.name};');
    }
    for (final PropFieldEntry field in writables) {
      lines.add('');
      lines.add('  @override');
      lines.add('  ${_fieldType(field)} get ${field.name} => _${field.name};');
      lines.add('');
      lines.add('  @override');
      lines.add('  set ${field.name}(${_fieldType(field)} value) {');
      lines.add('    _${field.name} = value;');
      lines.add('    _onWrite${_upperFirst(field.name)}?.call(value);');
      lines.add('  }');
      lines.add('');
      lines.add('  @override');
      lines.add(
        '  bool get canWrite${_upperFirst(field.name)} => '
        '_onWrite${_upperFirst(field.name)} != null;',
      );
    }
    if (!model.hasWritable) {
      // The mixin's copyWith is declared on the mixin and never implemented
      // by the user class, so it stays abstract for the concrete class —
      // override it with the same signature, constructing this class.
      lines.add('');
      lines.add('  @override');
      lines.add('  $props copyWith({${_copyWithParams(fields)}}) =>');
      lines.add('      $concrete(${_copyWithArgs(fields)});');
    }
    lines.add('}');
    return lines.join('\n');
  }

  /// The Dart type spelling of [field]'s property: the declared type of the
  /// constructor parameter. Scalars, lists, enums and nested props classes
  /// all spell through names the host file imports (the part-file rule).
  static String _fieldType(PropFieldEntry field) {
    final String? custom = field.customDartTypeName;
    if (custom != null) {
      return field.nullable ? '$custom?' : custom;
    }
    final String base = switch (field.kind) {
      PropFieldKind.string => 'String',
      PropFieldKind.number =>
        field.isInteger
            ? 'int'
            : field.isDouble
            ? 'double'
            : 'num',
      PropFieldKind.boolean => 'bool',
      PropFieldKind.stringList => 'List<String>',
      PropFieldKind.booleanList => 'List<bool>',
      // `List<num>` / `List<int>` / `List<double>`: the declared element
      // spelling rides the entry's isInteger/isDouble flags (ScalarType folds
      // all three into `number`), so the generated concrete class stores the
      // user's exact type.
      PropFieldKind.numberList =>
        field.isInteger
            ? 'List<int>'
            : field.isDouble
            ? 'List<double>'
            : 'List<num>',
      // A two-way field's generated record carries the bound VALUE, typed by
      // the scalar (the author declares `@A2uiGenWritable() final bool? value`).
      // The decoder reads it through the scalar accessor, which unwraps the
      // resolved WritableBinding. The builder writes back through the SDK's
      // `ComponentProps.writable(key)` on the node's resolved props, not
      // through this field. A writable over a structural enum class types the
      // field with the hand-written enum class itself (A2UIGEN_ISSUE #4).
      PropFieldKind.writable =>
        field.enumTypeName ??
            switch (field.scalar?.name) {
              'string' => 'String',
              'boolean' => 'bool',
              _ =>
                field.isInteger
                    ? 'int'
                    : field.isDouble
                    ? 'double'
                    : 'num',
            },
      PropFieldKind.enumerated => field.enumTypeName ?? 'Object',
      // The decoder reads a child with `raw.child`/`raw.children`, which return
      // the SDK's `ComponentNode`s — type the field with that name so the
      // generated mixin/concrete agree with the read.
      PropFieldKind.child => 'ComponentNode<ComponentImplementation>',
      PropFieldKind.childList => 'List<ComponentNode<ComponentImplementation>>',
      // The decoder reads an action field with `raw.action(k)`, which returns the
      // SDK's `NodeAction` closure — type the property with that name.
      PropFieldKind.action => 'NodeAction',
      PropFieldKind.nestedProps => field.nested!.propsClassName,
      PropFieldKind.arrayOfNestedProps =>
        'List<${field.nested!.propsClassName}>',
      PropFieldKind.any => 'Object',
      PropFieldKind.dynamicValue => 'Object',
    };
    return field.nullable ? '$base?' : base;
  }

  static String _concreteName(PropsModel model) => '_${model.propsClassName}';

  /// The `copyWith` parameter list: every parameter is nullable so an omitted
  /// argument means "keep the current value" (`?? this.<field>`). A nullable
  /// field's type already carries the `?`; a non-nullable field's type gets the
  /// single `?` that makes the parameter optional.
  String _copyWithParams(List<PropFieldEntry> fields) => fields
      .map(
        (PropFieldEntry f) =>
            '${f.nullable ? _fieldType(f) : '${_fieldType(f)}?'} ${f.name}',
      )
      .join(', ');

  String _copyWithArgs(List<PropFieldEntry> fields) => fields
      .map((PropFieldEntry f) => '${f.name}: ${f.name} ?? this.${f.name}')
      .join(', ');

  String _concreteParams(List<PropFieldEntry> fields) => fields
      .map(
        (PropFieldEntry f) => '${f.required ? 'required ' : ''}this.${f.name}',
      )
      .join(', ');

  String _toStringParts(List<PropFieldEntry> fields) =>
      fields.map((PropFieldEntry f) => '${f.name}: \$${f.name}').join(', ');

  /// The library the SDK-side `A2uiReturnType` / `AllowedCallers` enums — the
  /// ones the `FunctionApi` and `FunctionSpec` constructors take — are declared
  /// in: `package:a2ui_core/a2ui_core.dart`. A part file may contain no
  /// directives, so a bare name resolves through the *host* file's imports. Since
  /// the G4 root-cause fix the annotation surface has no copy of these enums of
  /// its own, so the host binds one bare name to the SDK enum and the part writes
  /// the enum literal directly. See [_sdkEnumLiteral].
  static const String _sdkEnumLibrary = 'package:a2ui_core/a2ui_core.dart';

  /// The SDK enum literal the part writes for an SDK-typed enum argument:
  /// `<EnumName>.<member>` — see [_sdkEnumLibrary]. The member name comes from the
  /// model field the reader resolved off the annotation / element model, never by
  /// string manipulation.
  static String _sdkEnumLiteral(String enumName, String member) {
    assert(_sdkEnumLibrary == 'package:a2ui_core/a2ui_core.dart');
    return '$enumName.$member';
  }

  static String _emitFunctionReturnLiteral(FunctionModel model) {
    final String variant = model.declaredReturnVariant ?? model.returnType.name;
    switch (variant) {
      case 'string':
        return 'A2uiFunctionReturn.string()';
      case 'number':
        return 'A2uiFunctionReturn.number()';
      case 'boolean':
        return 'A2uiFunctionReturn.boolean()';
      case 'array':
        final CodecRef? codec = model.returnCodec;
        if (codec != null) {
          return 'A2uiFunctionReturn.array(codec: ${codec.runtimeExpression})';
        }
        return 'A2uiFunctionReturn.array()';
      case 'any':
        return 'A2uiFunctionReturn.any()';
      case 'void_':
        return 'A2uiFunctionReturn.void_()';
      case 'validationResult':
        return 'A2uiFunctionReturn.validationResult()';
      case 'object':
        final CodecRef? codec = model.returnCodec;
        if (codec != null) {
          return 'A2uiFunctionReturn.object(codec: ${codec.runtimeExpression})';
        }
        return 'A2uiFunctionReturn.object()';
      default:
        return 'A2uiFunctionReturn.any()';
    }
  }

  // ---------------------------------------------------------------------------
  // FunctionApi
  // ---------------------------------------------------------------------------

  String _emitFunctionApi(FunctionModel model) {
    final String schema = _dartLiteral(
      _assembler.emitArgs(model, traits: model.traits),
      inline: true,
    );
    final List<String> lines = <String>[
      'final FunctionApi ${_functionApiName(model)} = FunctionApi(',
      "  name: '${_escape(model.functionName)}',",
      '  argumentSchema: Schema.fromMap($schema),',
      // Omit-by-default like allowedCallers/requiresUserActivation: the key is
      // emitted when the annotation spells returnType: or the reader inferred it
      // from the body's Dart signature.
      if (model.returnTypeDeclared)
        '  returnType: ${_sdkEnumLiteral('A2uiReturnType', model.returnType.name)},',
      if (model.description case final String description)
        "  description: '${_escape(description)}',",
      // Omit-by-default: FunctionApi treats a null as "undeclared".
      if (model.allowedCallers case final AllowedCallers allowedCallers)
        '  allowedCallers: ${_sdkEnumLiteral('AllowedCallers', allowedCallers.name)},',
      if (model.requiresUserActivation case final bool activation)
        '  requiresUserActivation: $activation,',
      ');',
    ];
    return lines.join('\n');
  }

  // ---------------------------------------------------------------------------
  // Args decoder (raw map)
  // ---------------------------------------------------------------------------

  String _emitArgsDecoder(FunctionModel model) {
    final List<String> locals = <String>[];
    final List<String> asserts = <String>[];
    for (final PropFieldEntry field in model.fields) {
      if (_isRoleField(field)) {
        final _AssertLines fieldAsserts = _decoderAsserts(
          model.functionName,
          field,
          _argsReadExpression(field),
        );
        locals.addAll(fieldAsserts.locals);
        asserts.addAll(fieldAsserts.lines);
      } else {
        locals.addAll(_codecDecodeLocalsForFunction(field));
        final _AssertLines fieldAsserts = _decoderAssertsForCodecField(
          model.functionName,
          field,
          component: false,
        );
        locals.addAll(fieldAsserts.locals);
        asserts.addAll(fieldAsserts.lines);
      }
    }
    final List<String> lines = <String>[
      '${model.argsClassName} ${_argsDecoderName(model)}'
          '(Map<String, Object?> raw, DataContext context) {',
      ...locals,
      ...asserts,
      // Constructs the GENERATED `_<Args>`: the user class is abstract (the
      // `with _$<Args>` shape), so the decoder instantiates the concrete the part
      // file supplies, typed by the user class.
      '  return _${model.argsClassName}(',
      for (final PropFieldEntry field in model.fields)
        '    ${field.name}: ${_argsFieldValueExpr(field, owner: model.argsClassName)},',
      '  );',
      '}',
    ];
    return lines.join('\n');
  }

  /// The raw-map read recipe for one args field, per [PropFieldKind] (the contract
  /// `code_emitter_test.dart` pins — the component recipes transplanted onto the
  /// raw map). `raw.list(k)` is the generated [_emitListHelper] helper (a raw map
  /// has no `list` method), deduped under `'list'`. Fallbacks follow the component
  /// decoder's rule: a required *and* non-nullable field gets `?? <defaultValue>`
  /// else the zero value; a required nullable or optional field is passed straight.
  String _argsReadExpression(PropFieldEntry field) {
    final String key = "'${field.name}'";
    final String rawString = "raw[$key] as String?";
    // Required + non-nullable enum: fromJson's nullable return cannot carry
    // the `??` fallback — the whole read comes from _enumFallback.
    if (field.kind == PropFieldKind.enumerated &&
        field.required &&
        !field.nullable) {
      return _enumFallback(field, rawString);
    }
    // A *nullable* enum is passed straight (same rule as [_readExpression]):
    // `fromJson` already returns `<Enum>?`, so an unknown or missing wire
    // value decodes to null and the nullable constructor accepts it — the
    // zero-value fallback would invent a member the agent never sent.
    if (field.kind == PropFieldKind.enumerated && field.nullable) {
      return '${field.enumTypeName}.fromJson($rawString)';
    }
    final String base = switch (field.kind) {
      PropFieldKind.string => "raw[$key] as String?",
      // `int` is the one number spelling whose field type is `int`, so the
      // read rounds the wire `num` to match (same rule as the props decoder's
      // writable read); every other number spelling reads the raw `num`.
      PropFieldKind.number =>
        field.isInteger ? '(${_roundRawNumber(key)})' : "raw[$key] as num?",
      PropFieldKind.boolean => "raw[$key] as bool?",
      PropFieldKind.stringList => 'raw.list($key).whereType<String>().toList()',
      PropFieldKind.booleanList => 'raw.list($key).whereType<bool>().toList()',
      // A number list (A2UIGEN_ISSUE #3): a raw map has no `asNumber` static,
      // so the element spelling filters `num` directly; the int spelling
      // rounds, the double spelling coerces.
      PropFieldKind.numberList =>
        field.isInteger
            ? "raw.list($key).whereType<num>()"
                  ".map((num n) => n.round()).toList()"
            : field.isDouble
            ? "raw.list($key).whereType<num>()"
                  ".map((num n) => n.toDouble()).toList()"
            : "raw.list($key).whereType<num>().toList()",
      PropFieldKind.enumerated => '${field.enumTypeName}.fromJson($rawString)',
      PropFieldKind.nestedProps =>
        '${_lowerFirst(field.nested!.propsClassName)}From(raw[$key])',
      PropFieldKind.arrayOfNestedProps =>
        '${_lowerFirst(field.nested!.propsClassName)}ListFrom(raw.list($key))',
      PropFieldKind.any => 'raw[$key]',
      PropFieldKind.dynamicValue => 'raw[$key] as Object?',
      // _checkArgsFields rejects these before emission; defensive.
      PropFieldKind.writable ||
      PropFieldKind.child ||
      PropFieldKind.childList ||
      PropFieldKind.action => 'null',
    };
    final bool isListKind =
        field.kind == PropFieldKind.stringList ||
        field.kind == PropFieldKind.booleanList ||
        field.kind == PropFieldKind.numberList;
    // Required and non-nullable lists decode to a non-null list.
    if (field.required && !field.nullable && isListKind) {
      return base;
    }
    // Optional/nullable lists are presence-aware (A2UIGEN_ISSUE #3): absent or
    // explicit null => null; a present list (including empty) => [].
    if (isListKind) {
      return "raw[$key] == null ? null : $base";
    }
    if (!field.required || field.nullable) return base;
    // Required and non-nullable: the read must not hand the constructor null.
    final String? fallback =
        _defaultLiteral(field.defaultValue) ?? _zeroValue(field.kind);
    return fallback == null ? base : '$base ?? $fallback';
  }

  /// The raw-map backing for `raw.list(k)`: a raw `Map<String, Object?>` has no
  /// `list` method, so the generator emits this private helper once per part file
  /// (deduped under `'list'`, like the writer under `'writer'`).
  String _emitListHelper() {
    return 'List<Object?> _a2uiListFrom(Object? value) =>\n'
        '    value is List<Object?> ? value : const <Object?>[];';
  }

  // ---------------------------------------------------------------------------
  // The `$`-base FunctionImplementation
  // ---------------------------------------------------------------------------

  String _emitFunctionImpl(FunctionModel model) {
    final String api = _functionApiName(model);
    final List<String> lines = <String>[
      'class ${model.functionBaseName} extends FunctionImplementation {',
      '  static const FunctionSpec spec = FunctionSpec(',
      "    '${_escape(model.functionName)}',",
      '    ${_dartLiteral(_assembler.emitArgs(model, traits: model.traits), inline: true)},',
      if (model.returnTypeDeclared)
        '    returnType: ${_emitFunctionReturnLiteral(model)},',
      if (model.description case final String description)
        "    description: '${_escape(description)}',",
      if (model.allowedCallers case final AllowedCallers allowedCallers)
        '    allowedCallers: ${_sdkEnumLiteral('AllowedCallers', allowedCallers.name)},',
      if (model.requiresUserActivation case final bool activation)
        '    requiresUserActivation: $activation,',
      '  );',
      '',
      '  ${model.functionBaseName}() : super(',
      '    name: $api.name,',
      '    argumentSchema: $api.argumentSchema,',
      '    returnType: $api.returnType,',
      if (model.description != null) '    description: $api.description,',
      if (model.allowedCallers case final AllowedCallers _)
        '    allowedCallers: $api.allowedCallers,',
      if (model.requiresUserActivation case final bool _)
        '    requiresUserActivation: $api.requiresUserActivation,',
      '  );',
      '',
      '  @override',
      '  Object? execute(',
      '    Map<String, dynamic> args,',
      '    DataContext context, [',
      '    CancellationSignal? cancellationSignal,',
      '  ]) {',
      ..._emitDirectFunctionExecuteBody(model),
      '  }',
      '}',
    ];
    return lines.join('\n');
  }

  List<String> _emitDirectFunctionExecuteBody(FunctionModel model) {
    final CodecRef? returnCodec = model.resolvedReturnCodec;
    // The array variant's codec is an ITEM codec: execute encodes each item of
    // the returned List through it (D10 element convention), not the whole list.
    final bool itemCodec =
        returnCodec != null && model.declaredReturnVariant == 'array';
    final bool nullableReturn =
        model.bodyReturnType.endsWith('?') ||
        model.bodyReturnType == 'dynamic' ||
        model.bodyReturnType == 'Object?' ||
        model.bodyReturnType == 'Null';
    if (!model.directParams) {
      final String callExpr =
          '${model.functionClassName}.${model.bodyName}('
          '${_argsDecoderName(model)}(args, context), context)';
      if (model.bodyReturnsVoid) {
        return <String>['    $callExpr;', '    return null;'];
      }
      if (returnCodec == null) {
        return <String>['    return $callExpr;'];
      }
      if (itemCodec) {
        return <String>[
          '    final __result = $callExpr;',
          if (nullableReturn) '    if (__result == null) return null;',
          '    return __result',
          '        .map((Object? __item) =>',
          '            ${returnCodec.runtimeExpression}.encode(',
          '              __item as ${returnCodec.typeArgument},',
          "              A2uiFunctionCodecContext(key: 'return', args: args.cast<String, Object?>(), dataContext: context),",
          '            ))',
          '        .toList();',
        ];
      }
      return <String>[
        '    final __result = $callExpr;',
        if (nullableReturn) '    if (__result == null) return null;',
        '    return ${returnCodec.runtimeExpression}.encode(',
        '      __result as ${returnCodec.typeArgument},',
        "      A2uiFunctionCodecContext(key: 'return', args: args.cast<String, Object?>(), dataContext: context),",
        '    );',
      ];
    }

    final List<String> out = <String>[];
    out.add(
      '    final Map<String, Object?> raw = args.cast<String, Object?>();',
    );
    for (final PropFieldEntry field in model.fields) {
      if (_isRoleField(field)) {
        final _AssertLines fieldAsserts = _decoderAsserts(
          model.functionName,
          field,
          _argsReadExpression(field),
        );
        out.addAll(fieldAsserts.locals);
        out.addAll(fieldAsserts.lines);
      } else {
        out.addAll(_codecDecodeLocalsForFunction(field));
        final _AssertLines fieldAsserts = _decoderAssertsForCodecField(
          model.functionName,
          field,
          component: false,
        );
        out.addAll(fieldAsserts.locals);
        out.addAll(fieldAsserts.lines);
      }
    }

    final String callPrefix = (!model.bodyReturnsVoid && returnCodec != null)
        ? '    final __result = ${model.functionClassName}.${model.bodyName}('
        : (model.bodyReturnsVoid
              ? '    ${model.functionClassName}.${model.bodyName}('
              : '    return ${model.functionClassName}.${model.bodyName}(');
    out.add(callPrefix);
    for (final PropFieldEntry field in model.fields) {
      final String valueExpr = _argsFieldValueExpr(
        field,
        owner: model.argsClassName,
      );
      if (field.kind == PropFieldKind.writable) {
        out.add("      ${field.name}: ${_writableWrapperExprFunction(field)},");
      } else {
        out.add('      ${field.name}: $valueExpr,');
      }
    }
    for (final ServiceParam service in model.serviceParams) {
      switch (service.kind) {
        case ServiceParamKind.dataContext:
          out.add('      ${service.name}: context,');
        case ServiceParamKind.buildContext:
        case ServiceParamKind.node:
        case ServiceParamKind.buildChild:
          // should not happen
          break;
      }
    }
    out.add('    );');
    if (model.bodyReturnsVoid) {
      out.add('    return null;');
    } else if (returnCodec != null) {
      if (nullableReturn) out.add('    if (__result == null) return null;');
      if (itemCodec) {
        out.add('    return __result');
        out.add('        .map((Object? __item) =>');
        out.add(
          '            ${returnCodec.runtimeExpression}.encode(',
        );
        out.add('              __item as ${returnCodec.typeArgument},');
        out.add(
          "              A2uiFunctionCodecContext(key: 'return', args: raw, dataContext: context),",
        );
        out.add('            ))');
        out.add('        .toList();');
      } else {
        out.add('    return ${returnCodec.runtimeExpression}.encode(');
        out.add('      __result as ${returnCodec.typeArgument},');
        out.add(
          "      A2uiFunctionCodecContext(key: 'return', args: raw, dataContext: context),",
        );
        out.add('    );');
      }
    }
    return out;
  }

  String _writableWrapperExprFunction(PropFieldEntry field) {
    final String valueExpr = _argsFieldValueExpr(field, owner: 'writable');
    // Function args writable: preserve behavior; no ComponentNode dispatch here.
    // Best effort: writable binding not supported the same way as component props.
    final String canWrite = 'false';
    final String onWrite = 'null';
    return "A2uiWritable<${_writableValueType(field)}>(value: $valueExpr, canWrite: $canWrite, onWrite: $onWrite)";
  }

  // ---------------------------------------------------------------------------
  // Schema const (D27)
  // ---------------------------------------------------------------------------

  String _emitSchemaConst(PropsModel model) {
    final String schema = _dartLiteral(
      _assembler.emit(model, traits: model.traits),
      inline: true,
    );
    return 'const Map<String, Object?> ${_schemaConstName(model)} = $schema;';
  }

  static String _schemaConstName(PropsModel model) =>
      '_${_lowerFirst(model.componentName)}Schema';

  // ---------------------------------------------------------------------------
  // ComponentApi
  // ---------------------------------------------------------------------------

  String _emitComponentApi(PropsModel model) {
    final List<String> lines = <String>[
      'final ComponentApi ${_apiName(model)} = ComponentApi(',
      "  name: '${_escape(model.componentName)}',",
      '  schema: Schema.fromMap(${_schemaConstName(model)}),',
      if (model.allowedParents case final List<String> parents)
        '  allowedParents: ${_listLiteral(parents)},',
      if (model.allowedChildren case final List<String> children)
        '  allowedChildren: ${_listLiteral(children)},',
      ');',
    ];
    return lines.join('\n');
  }

  // ---------------------------------------------------------------------------
  // Decoder
  // ---------------------------------------------------------------------------

  String _emitDecoder(PropsModel model) =>
      _emitDecoderBody(model, model.componentName, _decoderName(model));

  List<String> _emitCodecConstantsForModel(
    PropsModel model,
    Set<String> emittedCodecs,
  ) {
    final List<String> out = <String>[];
    void addCodec(String name, String source) {
      if (emittedCodecs.add(name)) out.add(source);
    }

    for (final PropFieldEntry field in model.fields) {
      // Structural enum codec (D11).
      if ((field.kind == PropFieldKind.enumerated ||
              (field.kind == PropFieldKind.writable &&
                  field.enumTypeName != null)) &&
          field.enumTypeName != null) {
        final String typeName = field.enumTypeName!;
        final String codecName = CodecRegistry.generatedCodecName(typeName);
        addCodec(codecName, _emitEnumCodec(typeName, codecName, field));
      }
      // Nested props codec (D11).
      if (field.kind == PropFieldKind.nestedProps ||
          field.kind == PropFieldKind.arrayOfNestedProps) {
        final PropsModel nested = field.nested!;
        // Recurse into nested model first.
        for (final String inner in _emitCodecConstantsForModel(
          nested,
          emittedCodecs,
        )) {
          out.add(inner);
        }
        final String typeName = nested.propsClassName;
        final String codecName = CodecRegistry.generatedCodecName(typeName);
        addCodec(codecName, _emitNestedPropsCodec(nested, codecName));
      }
    }
    return out;
  }

  String _emitEnumCodec(
    String typeName,
    String codecName,
    PropFieldEntry field,
  ) {
    final String schema = _dartLiteral(_enumCodecSchema(field), inline: true);
    final String className = '_${_upperFirst(codecName)}';
    return [
      'const A2uiCodec<$typeName> $codecName = $className();',
      '',
      'final class $className extends A2uiCodec<$typeName> {',
      '  const $className();',
      '',
      '  @override',
      '  Map<String, Object?> get schema => $schema;',
      '',
      '  @override',
      '  $typeName? decode(Object? raw, A2uiCodecContext ctx) =>',
      '      $typeName.fromJson(A2uiCodecContext.asString(raw));',
      '',
      '  @override',
      '  Object? encode($typeName value, A2uiCodecContext ctx) => value.toJson();',
      '}',
    ].join('\n');
  }

  String _emitNestedPropsCodec(PropsModel nested, String codecName) {
    final String typeName = nested.propsClassName;
    final String schema = _dartLiteral(
      _nestedPropsCodecSchema(nested),
      inline: true,
    );
    final String className = '_${_upperFirst(codecName)}';
    final String decodeName = '${_lowerFirst(typeName)}From';
    final List<String> encodeEntries = <String>[];
    for (final PropFieldEntry field in nested.fields) {
      encodeEntries.add("      '${field.name}': ${_nestedEncodeExpr(field)},");
    }
    return [
      'const A2uiCodec<$typeName> $codecName = $className();',
      '',
      'final class $className extends A2uiCodec<$typeName> {',
      '  const $className();',
      '',
      '  @override',
      '  Map<String, Object?> get schema => $schema;',
      '',
      '  @override',
      '  $typeName? decode(Object? raw, A2uiCodecContext ctx) => $decodeName(raw);',
      '',
      '  @override',
      '  Object? encode($typeName value, A2uiCodecContext ctx) => <String, Object?>{',
      ...encodeEntries,
      '    };',
      '}',
    ].join('\n');
  }

  String _nestedEncodeExpr(PropFieldEntry field) {
    final String access = 'value.${field.name}';
    if (_isRoleField(field)) return access;
    if (field.kind == PropFieldKind.enumerated) {
      return field.nullable || !field.required
          ? '$access?.toJson()'
          : '$access.toJson()';
    }
    if (field.kind == PropFieldKind.nestedProps) {
      final String codec = CodecRegistry.generatedCodecName(
        field.nested!.propsClassName,
      );
      // ctx is available in encode method
      final String ctx =
          "A2uiComponentCodecContext(key: '${field.name}', props: const ComponentProps({}))";
      // Encode nested with a simple context; nested codecs don't use sibling/props.
      if (field.nullable || !field.required) {
        return '$access == null ? null : $codec.encode($access, $ctx)';
      }
      return '$codec.encode($access, $ctx)';
    }
    if (field.kind == PropFieldKind.arrayOfNestedProps) {
      final String codec = CodecRegistry.generatedCodecName(
        field.nested!.propsClassName,
      );
      final String ctx =
          "A2uiComponentCodecContext(key: '${field.name}', props: const ComponentProps({}))";
      final String mapExpr =
          '$access.map((item) => $codec.encode(item, $ctx)).toList()';
      if (field.nullable || !field.required) {
        return '$access == null ? null : $mapExpr';
      }
      return mapExpr;
    }
    // Scalars/lists/any/dynamicValue - encode as-is (identity for shipped codecs).
    return access;
  }

  static Map<String, Object?> _enumCodecSchema(PropFieldEntry field) {
    final Map<String, Object?> schema = <String, Object?>{
      'type': 'string',
      'enum': <Object?>[...field.enumWireValues],
    };
    if (field.description case final String description) {
      schema['description'] = description;
    }
    return schema;
  }

  static Map<String, Object?> _nestedPropsCodecSchema(PropsModel nested) {
    final SchemaAssembler assembler = SchemaAssembler();
    final Map<String, Object?> componentSchema = assembler.emit(
      nested,
      traits: nested.traits,
    );
    final Map<String, Object?> compProps =
        (componentSchema['properties'] as Map).cast<String, Object?>();
    final Map<String, Object?> properties = <String, Object?>{};
    final List<String> required = <String>[];
    for (final PropFieldEntry field in nested.fields) {
      final Object? value = compProps[field.name];
      if (value != null) {
        properties[field.name] = value;
      }
      if (field.required) required.add(field.name);
    }
    return <String, Object?>{
      'type': 'object',
      'properties': properties,
      'required': <Object?>[...required],
    };
  }

  List<String> _codecDecodeLocalsForComponent(PropFieldEntry field) {
    final String name = field.name;
    final String key = "'${field.name}'";
    final String ctx = "A2uiComponentCodecContext(key: $key, props: raw)";
    if (field.kind == PropFieldKind.arrayOfNestedProps ||
        _isPrimitiveListElementOverride(field)) {
      final String elemCodec = _arrayElementCodecExpression(field);
      final String nestedType = _listElementDartType(field);
      return <String>[
        "  final Object? ${name}Raw = A2uiCodec.unwrapDeep(raw[$key]);",
        "  final List<$nestedType>? ${name}Decoded = ${name}Raw is List",
        "      ? ${name}Raw",
        "          .map((Object? item) => $elemCodec.decode(A2uiCodec.unwrapDeep(item), $ctx))",
        "          .whereType<$nestedType>()",
        "          .toList()",
        "      : null;",
      ];
    }
    final String codecExpr = _codecExpression(field)!;
    final String dartType = _fieldType(field);
    // Decode result is nullable.
    final String decodedType = dartType.endsWith('?') ? dartType : '$dartType?';
    return <String>[
      '  final $decodedType ${name}Decoded = $codecExpr.decode(',
      "    A2uiCodec.unwrapDeep(raw[$key]),",
      "    $ctx,",
      '  );',
    ];
  }

  List<String> _codecDecodeLocalsForFunction(PropFieldEntry field) {
    final String name = field.name;
    final String key = "'${field.name}'";
    final String ctx =
        "A2uiFunctionCodecContext(key: $key, args: raw, dataContext: context)";
    if (field.kind == PropFieldKind.arrayOfNestedProps ||
        _isPrimitiveListElementOverride(field)) {
      final String elemCodec = _arrayElementCodecExpression(field);
      final String nestedType = _listElementDartType(field);
      return <String>[
        "  final Object? ${name}Raw = A2uiCodec.unwrapDeep(raw[$key]);",
        "  final List<$nestedType>? ${name}Decoded = ${name}Raw is List",
        "      ? ${name}Raw",
        "          .map((Object? item) => $elemCodec.decode(A2uiCodec.unwrapDeep(item), $ctx))",
        "          .whereType<$nestedType>()",
        "          .toList()",
        "      : null;",
      ];
    }
    final String codecExpr = _codecExpression(field)!;
    final String dartType = _fieldType(field);
    final String decodedType = dartType.endsWith('?') ? dartType : '$dartType?';
    return <String>[
      '  final $decodedType ${name}Decoded = $codecExpr.decode(',
      "    A2uiCodec.unwrapDeep(raw[$key]),",
      "    $ctx,",
      '  );',
    ];
  }

  String _componentFieldValueExpr(PropsModel model, PropFieldEntry field) {
    if (_isRoleField(field)) return _readExpression(model, field);
    return _codecValueExpr(field, owner: model.propsClassName);
  }

  String _argsFieldValueExpr(PropFieldEntry field, {required String owner}) {
    if (_isRoleField(field)) return _argsReadExpression(field);
    return _codecValueExpr(field, owner: owner);
  }

  /// The final value expression for a codec-decoded [field], applying D14.
  String _codecValueExpr(PropFieldEntry field, {required String owner}) {
    final String name = field.name;
    final String decoded = '${name}Decoded';
    final bool isListKind =
        field.kind == PropFieldKind.stringList ||
        field.kind == PropFieldKind.booleanList ||
        field.kind == PropFieldKind.numberList ||
        field.kind == PropFieldKind.arrayOfNestedProps ||
        (field.customDartTypeName != null &&
            CodecRegistry.listElementTypeKeyOf(field.customDartTypeName!) !=
                null);
    // Optional/nullable lists are presence-aware (A2UIGEN_ISSUE #3): absent or
    // explicit null => null; a present list (including empty) => [].
    if (isListKind && (!field.required || field.nullable)) {
      // For lists, decoded is null when absent. Keep null for nullable/optional.
      // A present empty list decodes to [] (non-null), which is preserved.
      return decoded;
    }
    if (!field.required || field.nullable) {
      return decoded;
    }
    // Required and non-nullable: apply D14 fallback chain.
    final List<String> fallbacks = <String>[];
    final String? dartDefault = _dartDefaultExpr(field);
    if (dartDefault != null) fallbacks.add(dartDefault);
    // A user-provided codec (D9 level 2/3/4) that wins for the whole property
    // type decides the value itself: its `fallback` is `T?`, so it cannot
    // guarantee a non-null value, and the shipped per-kind fallback would invent
    // data the wire never sent. A required value must be present, so the only
    // fallback is the explicit Dart default; without one, the read throws the
    // same missing-value error the presence assert reports.
    final CodecRef? effective = field.resolvedCodec ?? field.codec;
    final bool codecMayHaveRuntimeFallback =
        effective != null &&
        effective.typeArgument.replaceAll('?', '') ==
            CodecRegistry.typeKeyOfField(field);
    if (codecMayHaveRuntimeFallback) {
      if (fallbacks.isEmpty) {
        return "$decoded ?? (throw FormatException('$owner.$name: missing required value'))";
      }
      return '$decoded ?? ${fallbacks.join(' ?? ')}';
    }
    // D14: dart default, then the shipped per-kind fallback that generated code
    // uses today. Generated codecs (enum / nested props) and shipped codec
    // constants have no fallback by construction, so the chain stays as before.
    final String? shipped = _shippedFallback(field);
    if (shipped != null) fallbacks.add(shipped);
    if (fallbacks.isEmpty) {
      // D14: no fallback exists - build-time error naming the field.
      throw InvalidGenerationSourceError(
        'Field "$name" of "$owner" is required and non-nullable but has no '
        'Dart default, no codec fallback, and no shipped fallback; the '
        'generator cannot produce a safe decode. Provide a Dart default value or a '
        'codec with a fallback.',
      );
    }
    return '$decoded ?? ${fallbacks.join(' ?? ')}';
  }

  static String? _dartDefaultExpr(PropFieldEntry field) {
    final Object? defaultValue = field.defaultValue;
    if (defaultValue == null) return null;
    if ((field.kind == PropFieldKind.enumerated ||
            (field.kind == PropFieldKind.writable &&
                field.enumTypeName != null)) &&
        defaultValue is String &&
        field.enumTypeName != null) {
      return "${field.enumTypeName}.fromJson('${_escape(defaultValue)}')";
    }
    return _defaultLiteral(defaultValue);
  }

  static String? _shippedFallback(PropFieldEntry field) {
    return switch (field.kind) {
      PropFieldKind.string => "''",
      PropFieldKind.number => '0',
      PropFieldKind.boolean => 'false',
      PropFieldKind.enumerated => () {
        if (field.enumMemberNames.isEmpty || field.enumTypeName == null) {
          return null;
        }
        return '${field.enumTypeName}.${field.enumMemberNames.first}';
      }(),
      PropFieldKind.writable when field.enumTypeName != null => () {
        if (field.enumMemberNames.isEmpty || field.enumTypeName == null) {
          return null;
        }
        return '${field.enumTypeName}.${field.enumMemberNames.first}';
      }(),
      PropFieldKind.writable => switch (field.scalar?.name) {
        'string' => "''",
        'boolean' => 'false',
        _ => '0',
      },
      PropFieldKind.stringList => '<String>[]',
      PropFieldKind.booleanList => '<bool>[]',
      PropFieldKind.numberList when field.isInteger => '<int>[]',
      PropFieldKind.numberList when field.isDouble => '<double>[]',
      PropFieldKind.numberList => '<num>[]',
      PropFieldKind.arrayOfNestedProps => '<${field.nested!.propsClassName}>[]',
      _ => null,
    };
  }

  /// Shared body for the component decoder:
  /// [decoderName] is the decoder's own function name. The `return` constructs the
  /// **generated** `_<Props>` (the same concrete class `copyWith` targets): with
  /// the redirecting-factory route deleted the user class is abstract and cannot
  /// be instantiated. The decoder's declared return type stays the user class.
  String _emitDecoderBody(PropsModel model, String label, String decoderName) {
    final String contextParam = ', ComponentNode<ComponentImplementation> node';
    final List<String> locals = <String>[];
    final List<String> asserts = <String>[];
    for (final PropFieldEntry field in model.fields) {
      if (_isRoleField(field)) {
        final _AssertLines fieldAsserts = _decoderAsserts(
          label,
          field,
          _readExpression(model, field),
        );
        locals.addAll(fieldAsserts.locals);
        asserts.addAll(fieldAsserts.lines);
      } else {
        locals.addAll(_codecDecodeLocalsForComponent(field));
        final _AssertLines fieldAsserts = _decoderAssertsForCodecField(
          label,
          field,
          component: true,
        );
        locals.addAll(fieldAsserts.locals);
        asserts.addAll(fieldAsserts.lines);
      }
    }
    final List<String> lines = <String>[
      '${model.propsClassName} $decoderName('
          'ComponentProps raw$contextParam) {',
      ...locals,
      ...asserts,
      '  return ${_concreteName(model)}(',
      for (final PropFieldEntry field in model.fields) ...<String>[
        '    ${field.name}: ${_componentFieldValueExpr(model, field)},',
        // Alongside the value read, a two-way field is passed the
        // `onWrite<Pascal>` closure that writes a new value back through the
        // SDK's `WritableBinding.set` — null when the payload gave the key no
        // data path. A writable enum maps the member back to its wire STRING
        // first: the data model holds the wire value, never the enum object
        // (A2UIGEN_ISSUE #4).
        if (field.kind == PropFieldKind.writable)
          '    onWrite${_upperFirst(field.name)}: ${_writableOnWriteExpr(field)},',
      ],
      '  );',
      '}',
    ];
    return lines.join('\n');
  }

  // ---------------------------------------------------------------------------
  // Codegen asserts
  // ---------------------------------------------------------------------------

  _AssertLines _decoderAssertsForCodecField(
    String componentName,
    PropFieldEntry field, {
    required bool component,
  }) {
    if (!field.validate) return const _AssertLines();
    final String label = '$componentName.${field.name}';
    final String key = "'${field.name}'";
    final List<String> locals = <String>[];
    final List<String> lines = <String>[];
    final String decoded = '${field.name}Decoded';

    final int? minItems = field.minItems;
    if (minItems != null &&
        (field.kind == PropFieldKind.stringList ||
            field.kind == PropFieldKind.booleanList ||
            field.kind == PropFieldKind.numberList ||
            field.kind == PropFieldKind.arrayOfNestedProps)) {
      if (field.required && !field.nullable) {
        final String listTarget = '($decoded ?? const [])';
        lines.add(
          "  assert($listTarget.length >= $minItems, "
          "'$label: expected at least $minItems ${minItems == 1 ? 'item' : 'items'}');",
        );
      } else {
        lines.add('  if ($decoded != null) {');
        lines.add(
          "    assert($decoded.length >= $minItems, "
          "'$label: expected at least $minItems ${minItems == 1 ? 'item' : 'items'}');",
        );
        lines.add('  }');
      }
    }

    final String? enumType = field.enumTypeName;
    final bool isEnumLike =
        (field.kind == PropFieldKind.enumerated && enumType != null) ||
        (field.kind == PropFieldKind.writable && enumType != null);
    if (isEnumLike) {
      final String wireLocal = '${field.name}Wire';
      final String rawRead =
          "A2uiCodecContext.asString(A2uiCodec.unwrapDeep(raw[$key]))";
      locals.add("  final String $wireLocal = $rawRead ?? 'null';");
      if (field.required && !field.nullable) {
        lines.add(
          "  if ($wireLocal == 'null') {\n"
          "    throw FormatException('$label: missing required value');\n"
          "  }\n"
          "  if ($decoded == null) {\n"
          "    throw FormatException("
          "'$label: ' + $wireLocal + ' is not a $enumType value');\n"
          "  }",
        );
      } else {
        lines.add(
          "  if ($wireLocal != 'null') {\n"
          "    if ($decoded == null) {\n"
          "      throw FormatException("
          "'$label: ' + $wireLocal + ' is not a $enumType value');\n"
          "    }\n"
          "  }",
        );
      }
    }

    final bool isListKind =
        field.kind == PropFieldKind.stringList ||
        field.kind == PropFieldKind.booleanList ||
        field.kind == PropFieldKind.numberList ||
        field.kind == PropFieldKind.arrayOfNestedProps;
    if (field.required &&
        !field.nullable &&
        !isEnumLike &&
        !isListKind &&
        !(_isDynamicScalar(field))) {
      final String rawPresence = "A2uiCodec.unwrapDeep(raw[$key])";
      lines.add(
        "  assert($rawPresence != null, '$label: missing required value');",
      );
    }
    return _AssertLines(locals: locals, lines: lines);
  }

  /// The decoder's `assert` lines for one [field], emitted between the reads and
  /// the `return` (the field read moves into a local named after the field, the
  /// check sits beside the fallback it complements, and the fallback stays for the
  /// release path). Returns the local declarations to emit alongside the assert
  /// lines. Emitted only where the field's **resolved** [PropFieldEntry.validate]
  /// is true: a `minItems` array field gets the length check, an `enumerated`
  /// field the `fromJson` round-trip check (the message carries the RAW wire
  /// string), and a required non-nullable field the presence check.
  /// `validate: false` at either level drops the field's asserts entirely. [read]
  /// is the field's read recipe (the same [_readExpression] the constructor call
  /// uses).
  _AssertLines _decoderAsserts(
    String componentName,
    PropFieldEntry field,
    String read,
  ) {
    if (!field.validate) return const _AssertLines();
    final String label = '$componentName.${field.name}';
    final List<String> locals = <String>[];
    final List<String> lines = <String>[];
    // The spelling: the read moves into a local named after the field when more
    // than one check (or a check plus the constructor argument) needs it; a single
    // check rides the read inline.
    String local(String type, String value) {
      locals.add('  final $type ${field.name} = $value;');
      return field.name;
    }

    final int? minItems = field.minItems;
    if (minItems != null &&
        (field.kind == PropFieldKind.stringList ||
            field.kind == PropFieldKind.booleanList ||
            field.kind == PropFieldKind.numberList ||
            field.kind == PropFieldKind.arrayOfNestedProps)) {
      // Verbatim: `assert(columns.length >= 1, 'Table.columns: expected at least 1
      // item')` — the singular 'item' for n == 1 is part of the pinned message.
      final String target = field.kind == PropFieldKind.stringList
          ? local('List<String>', read)
          : read;
      lines.add(
        "  assert($target.length >= $minItems, "
        "'$label: expected at least $minItems ${minItems == 1 ? 'item' : 'items'}');",
      );
    }
    final String? enumType = field.enumTypeName;
    if (field.kind == PropFieldKind.enumerated && enumType != null) {
      // Decode through <Enum>.fromJson, then assert non-null. The message carries
      // the raw wire string the decoder read, never the decoded enum. Two
      // spellings of the read carry a raw read to check: the plain recipe
      // `<Enum>.fromJson(<raw>)` (optional / nullable), and the required
      // non-nullable fallback `<raw> ?? <Enum>.fromJson('<w>')` (_enumFallback) —
      // there the check still rides the raw read.
      final RegExp fromJson = RegExp(
        '${RegExp.escape(enumType)}\\.fromJson\\((.+)\\)\$',
      );
      // The required non-nullable fallback, spelled by [_enumFallback]:
      // `<Enum>.fromJson(<raw>) ?? <Enum>.fromJson('<wire>')` (annotated
      // default) or `<Enum>.fromJson(<raw>) ?? <Enum>.<member>` (no default —
      // A2UIGEN_ISSUE #1). The raw read is taken **before** the first ` ?? `
      // (greedy `(.+)` would swallow the fallback tail too) and unwrapped out
      // of the `fromJson` call so the wire local keeps the plain string read.
      final int fallbackAt = read.indexOf(' ?? ');
      final RegExp fallback = RegExp(
        '${RegExp.escape(enumType)}'
        r"(\.fromJson\('[^']*'|\.[A-Za-z_][A-Za-z0-9_]*)$",
      );
      String? rawRead;
      if (fallbackAt > 0 && fallback.hasMatch(read.substring(fallbackAt + 4))) {
        final String beforeFallback = read.substring(0, fallbackAt);
        rawRead =
            fromJson.firstMatch(beforeFallback)?.group(1) ?? beforeFallback;
      } else if (fromJson.firstMatch(read) case final RegExpMatch match) {
        rawRead = match.group(1);
      }
      if (rawRead != null) {
        // The hoisted wire local: a non-nullable `String` local named
        // `<field>Wire` carrying the raw read with `?? 'null'` so a missing value
        // renders as the text `null` in the message. The message concatenates the
        // local — no `.toString()`, no inline raw read.
        final String wireLocal = '${field.name}Wire';
        locals.add("  final String $wireLocal = $rawRead ?? 'null';");
        final String decoded = local('$enumType?', read);
        if (field.required && !field.nullable) {
          // Required + non-nullable: a missing wire value is a missing
          // required value, so the message takes the presence spelling the
          // other required fields use; only a present-but-unknown wire value
          // is "not a <Enum> value".
          lines.add(
            "  if ($wireLocal == 'null') {\n"
            "    throw FormatException('$label: missing required value');\n"
            "  }\n"
            "  if ($decoded == null) {\n"
            "    throw FormatException("
            "'$label: ' + $wireLocal + ' is not a $enumType value');\n"
            "  }",
          );
        } else {
          // Optional / nullable enum: an ABSENT wire value decodes to null,
          // which the field accepts, so the check must fire only on a
          // PRESENT-but-unknown wire value. Guard the check on the raw being
          // non-null; a missing value stays null and passes.
          lines.add(
            "  if ($wireLocal != 'null') {\n"
            "    if ($decoded == null) {\n"
            "      throw FormatException("
            "'$label: ' + $wireLocal + ' is not a $enumType value');\n"
            "    }\n"
            "  }",
          );
        }
      }
    }
    if (field.required &&
        !field.nullable &&
        field.kind != PropFieldKind.enumerated &&
        field.kind != PropFieldKind.stringList &&
        field.kind != PropFieldKind.booleanList &&
        field.kind != PropFieldKind.numberList &&
        field.kind != PropFieldKind.arrayOfNestedProps &&
        // A Dynamic* scalar (no plain carrier) may carry a data binding whose
        // path is not yet set, so the unwrapped value is legitimately null;
        // presence is validated by the schema, not here.
        !(_isDynamicScalar(field))) {
      // Required + non-nullable asserts presence before the props are
      // constructed; the `?? <default>` / zero-value fallback stays for the release
      // path (both halves are kept).
      final String? rawRead = _presenceRead(read);
      if (rawRead != null) {
        // The check has to bind tighter than the `!=`, so a read that is not
        // already an atomic postfix expression — the args route's
        // `raw['k'] as String?` cast — is parenthesised.
        final String target = _isAtomicRead(rawRead) ? rawRead : '($rawRead)';
        lines.add(
          "  assert($target != null, '$label: missing required value');",
        );
      }
    }
    return _AssertLines(locals: locals, lines: lines);
  }

  /// Whether [read] is an atomic postfix expression — a plain call chain like
  /// `raw.string('k')` — and so needs no parentheses around a `!= null` check.
  /// A cast (`raw['k'] as String?`) or any other binary spelling is not.
  static bool _isAtomicRead(String read) =>
      !read.contains(' as ') &&
      !read.contains(' is ') &&
      !read.contains(' ?? ') &&
      !read.contains(' || ') &&
      !read.contains(' && ');

  /// The raw (pre-fallback) read of [read] for the presence assert: the
  /// recipe's base expression, with the decoder's `?? <fallback>` tail
  /// stripped. Null when the read is not a plain `base ?? fallback` spelling
  /// (a field whose read is already non-null needs no presence check).
  String? _presenceRead(String read) {
    final int at = read.indexOf(' ?? ');
    return at <= 0 ? null : read.substring(0, at);
  }

  /// The decoder read recipe for [field], per [PropFieldKind] (the contract
  /// `code_emitter_test.dart` pins). Fallbacks: a required *and* non-nullable
  /// field cannot receive null, so it gets `?? <defaultValue>` when
  /// `@A2uiGenProp(defaultValue:)` gives one, else the zero value (`''` / `0` /
  /// `false`); a required *nullable* field and an optional field are passed
  /// straight.
  String _readExpression(PropsModel model, PropFieldEntry field) {
    final String key = "'${field.name}'";
    // A writable over a structural enum class: the bound value is the wire
    // STRING, so it is decoded through the enum's fromJson like a plain
    // enumerated read (A2UIGEN_ISSUE #4). Required non-nullable rides the
    // decode-first enum fallback; a nullable/optional read passes straight.
    if (field.kind == PropFieldKind.writable && field.enumTypeName != null) {
      final String rawRead = 'raw.string($key)';
      if (field.required && !field.nullable) {
        return _enumFallback(field, rawRead);
      }
      return '${field.enumTypeName}.fromJson($rawRead)';
    }
    // A required *and* non-nullable enum cannot use the plain recipe: its
    // `fromJson` already returns `<EnumType>?`, so wrapping that call in `??` would
    // type-error. The whole read is spelled by the enum fallback instead.
    if (field.kind == PropFieldKind.enumerated &&
        field.required &&
        !field.nullable) {
      return _enumFallback(field, 'raw.string($key)');
    }
    // A *nullable* enum is passed straight: `fromJson` already returns `<Enum>?`,
    // so an unknown (or missing) wire value decodes to null and the nullable
    // constructor accepts it. Applying the zero value would invent a member the
    // agent never sent.
    if (field.kind == PropFieldKind.enumerated && field.nullable) {
      return '${field.enumTypeName}.fromJson(raw.string($key))';
    }
    final String base = switch (field.kind) {
      PropFieldKind.string => 'raw.string($key)',
      PropFieldKind.number => 'raw.number($key)',
      PropFieldKind.boolean => 'raw.boolean($key)',
      PropFieldKind.stringList => 'raw.list($key).whereType<String>().toList()',
      // A number list (A2UIGEN_ISSUE #3): each element is unwrapped through
      // the `asNumber` static (a resolved binding row is a num); the element
      // spelling's int-ness/double-ness rides the entry flags.
      PropFieldKind.numberList =>
        field.isInteger
            ? "raw.list($key).map(ComponentProps.asNumber)"
                  ".whereType<num>().map((num n) => n.round()).toList()"
            : field.isDouble
            ? "raw.list($key).map(ComponentProps.asNumber)"
                  ".whereType<num>().map((num n) => n.toDouble()).toList()"
            : "raw.list($key).map(ComponentProps.asNumber)"
                  ".whereType<num>().toList()",
      // A two-way prop resolves to a WritableBinding whose `value` is the
      // bound value; the scalar accessors unwrap it, so the field carries the
      // current value like a one-way prop. The builder writes back through
      // `ComponentProps.writable(key)` on the node's resolved props.
      PropFieldKind.writable => switch (field.scalar?.name) {
        'string' => 'raw.string($key)',
        'boolean' => 'raw.boolean($key)',
        _ => field.isInteger ? 'raw.number($key)?.round()' : 'raw.number($key)',
      },
      PropFieldKind.enumerated =>
        '${field.enumTypeName}.fromJson(raw.string($key))',
      // The decoder reads a child with `raw.child`/`raw.children`, which return the
      // SDK's `ComponentNode`s; the field is typed with that name (see
      // _fieldType), so the read needs no cast.
      PropFieldKind.child => 'raw.child($key)',
      PropFieldKind.childList => 'raw.children($key)',
      PropFieldKind.action => 'raw.action($key)',
      PropFieldKind.nestedProps =>
        '${_lowerFirst(field.nested!.propsClassName)}From(raw.value($key))',
      PropFieldKind.arrayOfNestedProps =>
        '${_lowerFirst(field.nested!.propsClassName)}ListFrom(raw.list($key))',
      // The untyped `any` prop passes through the resolved raw value
      // (A2UIGEN_ISSUE #2). The remaining function-route kinds cannot reach a
      // component decoder; keep them defensive.
      PropFieldKind.any => 'raw.value($key)',
      PropFieldKind.dynamicValue || PropFieldKind.booleanList => 'null',
    };
    final bool isListKind =
        field.kind == PropFieldKind.stringList ||
        field.kind == PropFieldKind.numberList ||
        field.kind == PropFieldKind.booleanList ||
        field.kind == PropFieldKind.arrayOfNestedProps;
    // Required and non-nullable lists must decode to a list (never null).
    if (field.required && !field.nullable && isListKind) {
      return base;
    }
    // Optional/nullable lists are presence-aware (A2UIGEN_ISSUE #3): an absent
    // key or an explicit null decodes to null; a present list (including the
    // empty one) decodes to [].
    if (isListKind) {
      return "raw.value($key) == null ? null : $base";
    }
    if (!field.required || field.nullable) return base;
    // Required and non-nullable: the read must not hand the constructor null.
    final String? fallback =
        _defaultLiteral(field.defaultValue) ?? _zeroValue(field.kind);
    return fallback == null ? base : '$base ?? $fallback';
  }

  /// The decoder call the adapter forwards.
  String _decoderCall(PropsModel model) => '${_decoderName(model)}(raw, node)';

  /// Whether [field] is a scalar that emits a Dynamic* union on the wire (a
  /// string/number/boolean component prop, or a two-way prop): it may carry a
  /// data binding whose path is not yet set, so its unwrapped value is
  /// legitimately null and a codegen presence assert on it would misfire.
  /// (The component route never honours the plain-scalar passthrough, so these
  /// kinds always emit the union.)
  static bool _isDynamicScalar(PropFieldEntry field) =>
      field.kind == PropFieldKind.string ||
      field.kind == PropFieldKind.number ||
      field.kind == PropFieldKind.boolean ||
      field.kind == PropFieldKind.writable;

  /// The whole read expression for a required *and* non-nullable `enumerated`
  /// field, where [rawRead] is the kind's plain string read. The plain recipe
  /// cannot be used: `fromJson` already returns `<EnumType>?`, so appending
  /// `?? <fallback>` would type-error, and the raw read must NEVER be
  /// discarded (A2UIGEN_ISSUE #1: hardcoding the first member silently drops
  /// the wire value — and `String? ?? <Enum>` would not even compile).
  /// Instead the raw read is decoded through `fromJson` first:
  /// `@A2uiGenProp(defaultValue: '<wire>')` →
  /// `<EnumType>.fromJson(<rawRead>) ?? <EnumType>.fromJson('<wire>')`; no
  /// default → `<EnumType>.fromJson(<rawRead>) ?? <EnumType>.` followed by
  /// the first declared member; an unresolvable enum type (defensive) →
  /// [rawRead] unchanged.
  String _enumFallback(PropFieldEntry field, String rawRead) {
    final String? type = field.enumTypeName;
    if (type == null) return rawRead;
    final Object? defaultValue = field.defaultValue;
    if (defaultValue is String) {
      final String wire = _escape(defaultValue);
      return '$type.fromJson($rawRead) ?? $type.fromJson(\'$wire\')';
    }
    if (field.enumMemberNames.isEmpty) return rawRead;
    return '$type.fromJson($rawRead) ?? $type.${field.enumMemberNames.first}';
  }

  /// The `onWrite<Pascal>` closure expression for a writable [field] (D15).
  String _writableOnWriteExpr(PropFieldEntry field) {
    final String key = "'${field.name}'";
    final String codecExpr = _codecExpression(field)!;
    final String ctx = "A2uiComponentCodecContext(key: $key, props: raw)";
    // D15: encode through the codec and write back. For a nullable writable the
    // closure accepts a nullable value but the codec's encode takes non-null T,
    // so a null is written as null and only a non-null value is encoded.
    final String encoded = field.nullable
        ? 'value == null ? null : $codecExpr.encode(value, $ctx)'
        : '$codecExpr.encode(value, $ctx)';
    final String setExpr = 'raw.writable($key)!.set($encoded)';
    return "raw.writable($key) == null ? null : (${_fieldType(field)} value) {"
        " try { $setExpr; }"
        " on A2uiDataError catch (error) {"
        " node.context!.surface.dispatchError("
        " A2uiRendererError("
        " code: error.code,"
        " surfaceId: node.context!.surface.id,"
        " message: error.message,"
        " path: error.path,"
        " ),"
        " );"
        " }"
        " }";
  }

  /// The zero value for a required non-nullable scalar field, mirroring the
  /// old emitter's rule. Null for kinds whose read is already non-null (an
  /// `enumerated` field's fallback is enum-shaped — see [_enumFallback]).
  String? _zeroValue(PropFieldKind kind) => switch (kind) {
    PropFieldKind.string => "''",
    PropFieldKind.number => '0',
    PropFieldKind.boolean => 'false',
    _ => null,
  };

  /// Whether [field] is a role carrier that keeps its current decode recipe
  /// (D11): action/child/children carriers are not `A2uiCodec` instances, and a
  /// call carrier is one unless it declares a codec that decodes its result.
  static bool _isRoleField(PropFieldEntry field) {
    if (CodecRegistry.isRoleCarrierKind(field.kind)) return true;
    return (field.calls != null || field.contract != null) &&
        field.codec == null;
  }

  /// The codec constant expression for [field], or null when the field keeps its
  /// current recipe (role carriers) or is assembled (array-of-nested-props).
  static String? _codecExpression(PropFieldEntry field) {
    if (_isRoleField(field)) return null;
    final CodecRef? fieldCodec = field.codec;
    final String typeKey = CodecRegistry.typeKeyOfField(field);
    // D9: effective user-provided codec (level 4/3/2) wins over defaults.
    final CodecRef? effective = field.resolvedCodec ?? fieldCodec;
    if (effective != null) {
      final String effectiveType = effective.typeArgument.replaceAll('?', '');
      if (effectiveType == typeKey) {
        return effective.runtimeExpression;
      }
      // Element-level override for a list type: array assembly (D10). The
      // whole-list codec expression is not used; callers use element assembly.
      final String? elementKey = CodecRegistry.listElementTypeKeyOf(typeKey);
      if (elementKey != null && effectiveType == elementKey) {
        return null;
      }
    }
    // Generated codec for structural enum / nested props / writable enum (D11).
    if (field.kind == PropFieldKind.enumerated ||
        field.kind == PropFieldKind.nestedProps ||
        (field.kind == PropFieldKind.writable && field.enumTypeName != null)) {
      final String typeName =
          field.enumTypeName ?? field.nested!.propsClassName;
      return CodecRegistry.generatedCodecName(typeName);
    }
    // Plain scalar carrier (selected by @A2uiGenProp(type:)).
    if (field.plainType != null) {
      final String? plain = CodecRegistry.shippedPlainCodecName(
        field.plainType!,
      );
      if (plain != null) return plain;
    }
    // Writable scalar.
    if (field.kind == PropFieldKind.writable) {
      return switch (field.scalar?.name) {
        'string' => 'string',
        'boolean' => 'boolean',
        _ => field.isInteger ? 'integer' : 'number',
      };
    }
    // Shipped leaf by kind.
    return switch (field.kind) {
      PropFieldKind.string => 'string',
      PropFieldKind.boolean => 'boolean',
      PropFieldKind.number => field.isInteger ? 'integer' : 'number',
      PropFieldKind.stringList => 'stringList',
      PropFieldKind.booleanList => 'booleanList',
      PropFieldKind.numberList => 'numberList',
      PropFieldKind.any => 'any',
      PropFieldKind.dynamicValue => 'dynamicValue',
      // arrayOfNestedProps: assembled per element (D10) using the element codec.
      PropFieldKind.arrayOfNestedProps => null,
      // Role carriers / defensive.
      PropFieldKind.child ||
      PropFieldKind.childList ||
      PropFieldKind.action => null,
      PropFieldKind.writable => null,
      PropFieldKind.enumerated => null,
      PropFieldKind.nestedProps => null,
    };
  }

  /// The element codec expression for an array-assembled field.
  static String _arrayElementCodecExpression(PropFieldEntry field) {
    final String typeKey = CodecRegistry.typeKeyOfField(field);
    final String? elementKey = CodecRegistry.listElementTypeKeyOf(typeKey);
    final CodecRef? effective = field.resolvedCodec ?? field.codec;
    if (effective != null &&
        elementKey != null &&
        effective.typeArgument.replaceAll('?', '') == elementKey) {
      return effective.runtimeExpression;
    }
    final PropsModel nested = field.nested!;
    return CodecRegistry.generatedCodecName(nested.propsClassName);
  }

  /// Whether [field] is a primitive list whose effective codec targets the
  /// element type (D10 array assembly driven by a level 2/3/4 element codec).
  static bool _isPrimitiveListElementOverride(PropFieldEntry field) {
    final CodecRef? effective = field.resolvedCodec ?? field.codec;
    if (effective == null) return false;
    final String typeKey = CodecRegistry.typeKeyOfField(field);
    final String? elementKey = CodecRegistry.listElementTypeKeyOf(typeKey);
    final bool elementCodec =
        elementKey != null &&
        effective.typeArgument.replaceAll('?', '') == elementKey;
    if (!elementCodec) return false;
    if (field.kind == PropFieldKind.stringList ||
        field.kind == PropFieldKind.booleanList ||
        field.kind == PropFieldKind.numberList) {
      return true;
    }
    // Custom opaque list type (e.g. List<Foo> without @A2uiGenProps, or
    // List<T> generic arg) decoded via an element codec.
    final String? custom = field.customDartTypeName;
    return custom != null && CodecRegistry.listElementTypeKeyOf(custom) != null;
  }

  static String _listElementDartType(PropFieldEntry field) {
    final String? custom = field.customDartTypeName;
    if (custom != null) {
      final String? elementKey = CodecRegistry.listElementTypeKeyOf(custom);
      if (elementKey != null) return elementKey;
    }
    return switch (field.kind) {
      PropFieldKind.stringList => 'String',
      PropFieldKind.booleanList => 'bool',
      PropFieldKind.numberList when field.isInteger => 'int',
      PropFieldKind.numberList when field.isDouble => 'double',
      PropFieldKind.numberList => 'num',
      PropFieldKind.arrayOfNestedProps => field.nested!.propsClassName,
      _ => 'Object?',
    };
  }

  /// The read for an `int`-typed number field: the wire carries a `num`, so
  /// the raw read rounds it to the field's `int` (and reads a non-number as
  /// null, like the plain `as num?` read does).
  String _roundRawNumber(String key) =>
      "raw[$key] is num ? (raw[$key] as num).round() : null";

  // ---------------------------------------------------------------------------
  // Nested sub-decoders
  // ---------------------------------------------------------------------------

  /// The sub-decoder for one nested props class. An `arrayOfNestedProps` field
  /// gets `<camelOfNested>ListFrom(List<Object?> items)`, mapping each item map to
  /// a nested props *instance* through the generated concrete class `_<Nested>`'s
  /// constructor; a `nestedProps` field gets
  /// `<camelOfNested>From(Object? value)`: unwraps the runtime value
  /// `raw.value(...)` returns, then decodes only when the unwrapped value is a
  /// `Map<Object?, Object?>` (null / non-map → null).
  String _emitNestedDecoder(PropFieldEntry field) {
    final PropsModel nested = field.nested!;
    final String camel = _lowerFirst(nested.propsClassName);
    final String concrete = _concreteName(nested);
    final List<String> out = <String>[];

    // Singular decoder (used by generated codec and by single nested fields).
    out.addAll(<String>[
      '${nested.propsClassName}? ${camel}From(Object? value) {',
      '  if (A2uiCodec.unwrapDeep(value) case final Map<Object?, Object?> map) {',
      '    final ComponentProps raw = ComponentProps(map.cast<String, Object?>());',
    ]);
    for (final PropFieldEntry inner in nested.fields) {
      if (!_isRoleField(inner)) {
        out.addAll(_codecDecodeLocalsForComponent(inner));
      }
    }
    out.add('    return $concrete(');
    for (final PropFieldEntry inner in nested.fields) {
      out.add(
        '      ${inner.name}: ${_isRoleField(inner) ? _nestedReadExpression(nested, inner) : _codecValueExpr(inner, owner: nested.propsClassName)},',
      );
    }
    out.addAll(<String>['    );', '  }', '  return null;', '}']);

    if (field.kind == PropFieldKind.arrayOfNestedProps) {
      out.add('');
      out.addAll(<String>[
        'List<${nested.propsClassName}> ${camel}ListFrom(List<Object?> items) {',
        '  return [',
        '    for (final Object? item in items)',
        '      if (${camel}From(item) case final ${nested.propsClassName} value) value,',
        '  ];',
        '}',
      ]);
    }
    return out.join('\n');
  }

  /// The literal read recipe for one field of a nested props class, against the
  /// item map variable `map`: the `ComponentProps.asString/asNumber/asBoolean`
  /// statics for scalars, the enum's `fromJson` over `asString` for enums, and a
  /// filtered cast for string lists. Fallbacks follow the same rule as the
  /// component decoder's [_readExpression].
  String _nestedReadExpression(PropsModel nested, PropFieldEntry field) {
    final String key = "'${field.name}'";
    final String asString = 'ComponentProps.asString(map[$key])';
    // Required + non-nullable enum: fromJson's nullable return cannot carry
    // the `??` fallback — the whole read comes from _enumFallback.
    if (field.kind == PropFieldKind.enumerated &&
        field.required &&
        !field.nullable) {
      return _enumFallback(field, asString);
    }
    // A *nullable* enum is passed straight (same rule as [_readExpression]):
    // `fromJson` already returns `<Enum>?`, so an unknown or missing wire
    // value decodes to null and the nullable constructor accepts it — the
    // zero-value fallback would invent a member the agent never sent.
    if (field.kind == PropFieldKind.enumerated && field.nullable) {
      return '${field.enumTypeName}.fromJson($asString)';
    }
    final String base = switch (field.kind) {
      PropFieldKind.string => 'ComponentProps.asString(map[$key])',
      PropFieldKind.number => 'ComponentProps.asNumber(map[$key])',
      PropFieldKind.boolean => 'ComponentProps.asBoolean(map[$key])',
      PropFieldKind.stringList =>
        '(ComponentProps.unwrap(map[$key]) as List<Object?>? ?? const [])'
            '.whereType<String>()'
            '.toList()',
      // A number list (A2UIGEN_ISSUE #1): mirror the component numberList
      // recipe, adapted to the nested item-map read. Finite filtering is applied
      // as required by the issue.
      PropFieldKind.numberList =>
        field.isInteger
            ? "(ComponentProps.unwrap(map[$key]) as List<Object?>? ?? const [])"
                  '.map(ComponentProps.asNumber)'
                  '.whereType<num>()'
                  '.where((num n) => n.isFinite)'
                  '.map((num n) => n.round())'
                  '.toList()'
            : field.isDouble
            ? "(ComponentProps.unwrap(map[$key]) as List<Object?>? ?? const [])"
                  '.map(ComponentProps.asNumber)'
                  '.whereType<num>()'
                  '.where((num n) => n.isFinite)'
                  '.map((num n) => n.toDouble())'
                  '.toList()'
            : "(ComponentProps.unwrap(map[$key]) as List<Object?>? ?? const [])"
                  '.map(ComponentProps.asNumber)'
                  '.whereType<num>()'
                  '.where((num n) => n.isFinite)'
                  '.toList()',
      PropFieldKind.enumerated => '${field.enumTypeName}.fromJson($asString)',
      _ => 'map[$key]',
    };
    final bool isListKind =
        field.kind == PropFieldKind.stringList ||
        field.kind == PropFieldKind.numberList;
    // Required and non-nullable lists decode to a non-null list.
    if (field.required && !field.nullable && isListKind) {
      return base;
    }
    // Optional/nullable lists are presence-aware (A2UIGEN_ISSUE #3): absent or
    // explicit null => null; a present list (including empty) => [].
    if (isListKind) {
      final String probe = "ComponentProps.unwrap(map[$key])";
      return '$probe == null ? null : $base';
    }
    if (!field.required || field.nullable) return base;
    final String? fallback =
        _defaultLiteral(field.defaultValue) ?? _zeroValue(field.kind);
    return fallback == null ? base : '$base ?? $fallback';
  }

  // ---------------------------------------------------------------------------
  // The `$`-base ComponentImplementation
  // ---------------------------------------------------------------------------

  String _emitAdapter(PropsModel model) {
    final List<String> args = <String>[
      'name: ${_apiName(model)}.name',
      'schema: ${_apiName(model)}.schema',
    ];
    if (model.allowedParents case final List<String> parents) {
      args.add('allowedParents: ${_listLiteral(parents)}');
    }
    if (model.allowedChildren case final List<String> children) {
      args.add('allowedChildren: ${_listLiteral(children)}');
    }
    final bool buildChild = model.takesBuildChild;
    final List<String> lines = <String>[
      'class ${model.componentBaseName} extends ComponentImplementation {',
      '  static const ComponentSpec spec = ComponentSpec(',
      "    '${_escape(model.componentName)}',",
      '    ${_schemaConstName(model)},',
      if (model.allowedParents case final List<String> parents)
        "    allowedParents: ${_listLiteral(parents)},",
      if (model.allowedChildren case final List<String> children)
        "    allowedChildren: ${_listLiteral(children)},",
      '  );',
      '',
      '  ${model.componentBaseName}() : super(',
      for (final String arg in args) '    $arg,',
      '    builder: (BuildContext context,',
      '        ComponentNode<ComponentImplementation> node,',
      '        ComponentProps raw,',
      if (buildChild) '        ChildWidgetBuilder buildChild) {',
      if (!buildChild) '        Object? _) {',
      ..._emitDirectComponentBuildBody(model),
      '        },',
      '  );',
      '}',
    ];
    return lines.join('\n');
  }

  List<String> _emitDirectComponentBuildBody(PropsModel model) {
    if (!model.directParams) {
      final bool buildChild = model.takesBuildChild;
      return <String>[
        '      return ${model.componentClassName}.build(',
        '          context,',
        '          A2uiGenNode(node),',
        '          ${_decoderCall(model)},',
        if (buildChild) '          buildChild,',
        '        );',
      ];
    }
    final List<String> out = <String>[];
    for (final PropFieldEntry field in model.fields) {
      if (_isRoleField(field)) {
        final _AssertLines fieldAsserts = _decoderAsserts(
          model.componentName,
          field,
          _readExpression(model, field),
        );
        out.addAll(fieldAsserts.locals.map((String l) => '    $l'.trimRight()));
        out.addAll(fieldAsserts.lines.map((String l) => '    $l'.trimRight()));
      } else {
        out.addAll(
          _codecDecodeLocalsForComponent(field)
              .map((String l) => '    $l'.trimRight()),
        );
        final _AssertLines fieldAsserts = _decoderAssertsForCodecField(
          model.componentName,
          field,
          component: true,
        );
        out.addAll(fieldAsserts.locals.map((String l) => '    $l'.trimRight()));
        out.addAll(fieldAsserts.lines.map((String l) => '    $l'.trimRight()));
      }
    }

    out.add('      return ${model.componentClassName}.build(');
    for (final PropFieldEntry field in model.fields) {
      if (field.kind == PropFieldKind.writable) {
        out.add("        ${field.name}: ${_writableWrapperExpr(field)},");
      } else {
        out.add(
          '        ${field.name}: ${_componentFieldValueExpr(model, field)},',
        );
      }
    }
    for (final ServiceParam service in model.serviceParams) {
      switch (service.kind) {
        case ServiceParamKind.buildContext:
          out.add('        ${service.name}: context,');
        case ServiceParamKind.node:
          out.add('        ${service.name}: A2uiGenNode(node),');
        case ServiceParamKind.dataContext:
          out.add('        ${service.name}: node.context!.data,');
        case ServiceParamKind.buildChild:
          out.add('        ${service.name}: buildChild,');
      }
    }
    out.add('      );');
    return out;
  }

  String _writableWrapperExpr(PropFieldEntry field) {
    final String key = "'${field.name}'";
    final String valueExpr = _componentFieldValueExprForWritable(field);
    final String onWrite = _writableOnWriteExpr(field);
    final String canWrite = "raw.writable($key) != null";
    return "A2uiWritable<${_writableValueType(field)}>(value: $valueExpr, canWrite: $canWrite, onWrite: $onWrite)";
  }

  String _componentFieldValueExprForWritable(PropFieldEntry field) {
    if (_isRoleField(field)) {
      return _readExpressionWritableValue(field);
    }
    return _codecValueExpr(field, owner: 'writable');
  }

  String _readExpressionWritableValue(PropFieldEntry field) {
    final String key = "'${field.name}'";
    if (field.enumTypeName != null) {
      final String rawRead = 'raw.string($key)';
      if (field.required && !field.nullable) {
        return _enumFallback(field, rawRead);
      }
      return '${field.enumTypeName}.fromJson($rawRead)';
    }
    return switch (field.scalar?.name) {
      'string' => "raw.string($key) ?? ''",
      'boolean' => 'raw.boolean($key) ?? false',
      _ =>
        field.isInteger
            ? '(raw.number($key)?.round() ?? 0)'
            : '(raw.number($key) ?? 0)',
    };
  }

  String _writableValueType(PropFieldEntry field) {
    if (field.enumTypeName != null) {
      final String base = field.enumTypeName!;
      return (field.nullable && !field.required) ? '$base?' : base;
    }
    final String base = switch (field.scalar?.name) {
      'string' => 'String',
      'boolean' => 'bool',
      _ =>
        field.isInteger
            ? 'int'
            : field.isDouble
            ? 'double'
            : 'num',
    };
    return base;
  }

  // ---------------------------------------------------------------------------
  // Naming
  // ---------------------------------------------------------------------------

  static String _apiName(PropsModel model) =>
      '${_lowerFirst(model.componentName)}ComponentApi';

  static String _decoderName(PropsModel model) =>
      '${_lowerFirst(model.componentName)}PropsFrom';

  static String _functionApiName(FunctionModel model) =>
      '${_lowerFirst(model.functionName)}FunctionApi';

  /// The decoder's name for [model]: the function's contract name (the required
  /// `@A2uiGenFunction('formatPrice')` value, never derived from the args class name)
  /// lower-camel-cased with `ArgsFrom` appended.
  static String _argsDecoderName(FunctionModel model) =>
      '${_lowerFirst(model.functionName)}ArgsFrom';

  /// `TableCatalogDefinition` → `Table`; a name without the suffix passes
  /// through.
  static String _catalogBase(String definitionClassName) =>
      definitionClassName.endsWith('CatalogDefinition')
      ? definitionClassName.substring(
          0,
          definitionClassName.length - 'CatalogDefinition'.length,
        )
      : definitionClassName;

  // ---------------------------------------------------------------------------
  // Schema-map literals
  // ---------------------------------------------------------------------------

  /// The [SchemaAssembler] output merged across [models], with the catalog-level
  /// definitions each component recorded (e.g. the `Weight` def). Used by
  /// [emitCatalog] so the emitted `catalogDefRef` markers resolve. Definitions
  /// are deduped by key (first wins), matching the JSON export's merge.
  static Map<String, Object?> _mergedComponentDefinitions(
    List<PropsModel> models,
  ) {
    final SchemaAssembler schema = SchemaAssembler();
    final Map<String, Object?> definitions = <String, Object?>{};
    for (final PropsModel model in models) {
      schema.emit(model, traits: model.traits);
      final Map<String, Object?>? source = schema.lastCatalogDefinitions;
      if (source == null) continue;
      for (final MapEntry<String, Object?> entry in source.entries) {
        definitions.putIfAbsent(entry.key, () => entry.value);
      }
    }
    return definitions;
  }

  /// The catalog definitions for a catalog with no components to emit: the
  /// `Weight` definition every component's `catalogDefRef` resolves against.
  static Map<String, Object?> _weightDefinitions() {
    final SchemaAssembler schema = SchemaAssembler();
    schema.emit(
      PropsModel(
        componentName: '_WeightProbe',
        propsClassName: '_WeightProbeProps',
        // Internal probe model: the names are placeholders, the probe only
        // exists to fold the catalog-level `Weight` definition.
        componentClassName: '_WeightProbeComponent',
        componentBaseName: r'$_WeightProbeComponent',
        builderName: '',
        fields: const <PropFieldEntry>[],
      ),
    );
    return Map<String, Object?>.of(schema.lastCatalogDefinitions ?? const {});
  }

  /// Merges the library-wide shared codec definitions [shared] into
  /// [definitions] (first write wins, matching the catalog `definitions:`
  /// merge rule), so every recorded `catalogDefRef` resolves.
  static void _mergeSharedDefs(
    Map<String, Object?> definitions,
    Map<String, Object?> shared,
  ) {
    for (final MapEntry<String, Object?> entry in shared.entries) {
      definitions.putIfAbsent(entry.key, () => entry.value);
    }
  }

  /// A JSON value as a Dart source literal. [inline] renders every map/list on one
  /// line — used for the schema map so the `Schema.fromMap(...)` call stays a
  /// single statement the part-file formatter cannot re-break (the test pins
  /// single-line fragments of it). Once a subtree is requested inline it stays
  /// inline all the way down. Otherwise maps and lists go multi-line with 2-space
  /// nesting.
  static String _dartLiteral(Object? value, {bool inline = false}) {
    // Once a subtree is requested inline it stays inline: an inline parent forces
    // every descendant map/list inline too, so a nested `properties` or `items` map
    // can never fall back to the multi-line arms and break a pinned single-line
    // fragment.
    final bool deep = inline;
    if (value == null) return 'null';
    if (value is bool || value is num) return '$value';
    if (value is String) return "'${_escape(value)}'";
    if (value is List) {
      final String body = value
          .map((Object? e) => _dartLiteral(e, inline: deep))
          .join(', ');
      if (inline) return '<Object?>[$body]';
      if (value.isEmpty) return '<Object?>[]';
      return '<Object?>[\n${_indentLines('$body,')}\n]';
    }
    if (value is Map) {
      final String body = value.entries
          .map(
            (MapEntry<Object?, Object?> entry) =>
                '${_dartLiteral(entry.key, inline: deep)}: '
                '${_dartLiteral(entry.value, inline: deep)}',
          )
          .join(', ');
      if (inline) return '<String, Object?>{$body}';
      if (value.isEmpty) return '<String, Object?>{}';
      return '<String, Object?>{\n${_indentLines('$body,')}\n}';
    }
    throw ArgumentError.value(
      value,
      'value',
      'not a JSON-representable constant; a @A2uiGenProp(defaultValue:) must be '
          'a String, num, bool, List, or Map',
    );
  }

  static String _indentLines(String block) =>
      block.split('\n').map((String line) => '  $line').join('\n');

  // ---------------------------------------------------------------------------
  // Small helpers (mirroring the old emitter's private ones)
  // ---------------------------------------------------------------------------

  static String? _defaultLiteral(Object? value) {
    if (value is String) return "'${_escape(value)}'";
    if (value is bool || value is num) return '$value';
    return null;
  }

  String _listLiteral(List<String> values) =>
      '<String>[${values.map((String v) => "'${_escape(v)}'").join(', ')}]';

  static String _escape(String value) => value
      .replaceAll(r'\', r'\\')
      .replaceAll("'", r"\'")
      .replaceAll(r'$', r'\$')
      .replaceAll('\n', r'\n');

  /// A Dart triple-single-quoted string literal for a (possibly multi-line)
  /// instructions text. Escapes backslashes and `$` so the content is preserved
  /// verbatim; single quotes are safe inside a triple-quoted literal.
  static String _multilineLiteral(String value) {
    final String escaped = value
        .replaceAll(r'\', r'\\')
        .replaceAll(r'$', r'\$')
        .replaceAll("'''", r"\'\'\'");
    return "'''$escaped'''";
  }
}

/// What [CodeEmitter._decoderAsserts] produced for one field: the local
/// declarations the checks hoisted (emitted first), and the `assert` lines that
/// read them (emitted after every field's locals).
class _AssertLines {
  const _AssertLines({
    this.locals = const <String>[],
    this.lines = const <String>[],
  });

  /// Local declarations, e.g. `  final List<String> columns = ...;`.
  final List<String> locals;

  /// Assert lines, e.g. `  assert(columns.length >= 1, '...');`.
  final List<String> lines;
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

String _lowerFirst(String value) =>
    value.isEmpty ? value : value[0].toLowerCase() + value.substring(1);
