/// Resolves `@A2uiGenCatalog` definitions into [CatalogModel]s.
library;

import 'package:analyzer/dart/constant/value.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:source_gen/source_gen.dart';

import 'annotation_checkers.dart';
import 'annotation_reader.dart';
import 'code_emitter.dart';
import 'codec_registry.dart';
import 'element_reader.dart';
import 'instructions.dart';
import 'library_index.dart';
import 'props_model.dart';
import 'props_reader.dart';

/// Resolves catalog definitions for the builder and the exporter.
class CatalogResolver {
  /// Creates a resolver.
  CatalogResolver(this._reader);

  final ElementReader _reader;

  /// The parsed [CatalogModel] for the `@A2uiGenCatalog`-annotated [definition].
  ///
  /// The single catalog resolver for the builder and the exporter. Resolves
  /// component/function entries through the definition's own library, the same
  /// route the generation pipeline takes.
  CatalogModel resolveCatalog(InterfaceElement definition) {
    final PropsReader reader = PropsReader();
    final AnnotationReader annotations = AnnotationReader(_reader);
    final LibraryIndex index = LibraryIndex(_reader);
    final LibraryElement library = definition.library;
    final Map<String, PropsModel> models = <String, PropsModel>{};
    final Map<String, FunctionModel> functionModels = <String, FunctionModel>{};
    final Map<String, InterfaceElement> propsClasses =
        <String, InterfaceElement>{};
    for (final InterfaceElement klass in library.classes) {
      if (index.hasAnnotation(annotations, klass, A2uiMarker.a2uiGenProps)) {
        propsClasses[klass.name ?? ''] = klass;
      }
    }
    for (final InterfaceElement klass in library.classes) {
      if (!index.hasAnnotation(
        annotations,
        klass,
        A2uiMarker.a2uiGenComponent,
      )) {
        continue;
      }
      final String? propsName = LibraryIndex.buildPropsParameterName(klass);
      if (propsName == null || !propsClasses.containsKey(propsName)) continue;
      models[klass.name ?? ''] = reader.readProps(klass);
    }
    for (final InterfaceElement klass in library.classes) {
      if (!index.hasAnnotation(
        annotations,
        klass,
        A2uiMarker.a2uiGenFunction,
      )) {
        continue;
      }
      final String? argsName = LibraryIndex.callArgsParameterName(klass);
      final InterfaceElement? argsClass = argsName == null
          ? null
          : (propsClasses[argsName] ??
                index.resolveImportedProps(annotations, library, argsName));
      if (argsClass == null) continue;
      functionModels[klass.name ?? ''] = reader.readFunction(klass);
    }
    return readCatalog(
      definition,
      models,
      reader,
      propsClasses,
      functionModels,
      library,
      annotations,
      index,
    );
  }

  /// The [CatalogModel] for the `@A2uiGenCatalog`-annotated [definition].
  CatalogModel readCatalog(
    InterfaceElement definition,
    Map<String, PropsModel> models,
    PropsReader reader,
    Map<String, InterfaceElement> propsClasses,
    Map<String, FunctionModel> functionModels,
    LibraryElement library,
    AnnotationReader annotations,
    LibraryIndex index, {
    Map<String, Map<String, CatalogResolution>>? seenByOwner,
  }) {
    final DartObject? annotation = index.annotationValue(
      definition,
      A2uiMarker.a2uiGenCatalog,
    );
    String catalogId;
    String? title;
    String? description;
    String? protocolVersion;
    List<String> componentNames;
    List<String> functionNames;
    // Prefer the AST spelling of `components:`/`functions:` when readable.
    final CatalogArgs? ast = index.readCatalogAst(definition);
    if (ast != null && ast.components.isNotEmpty) {
      componentNames = ast.components;
    } else if (annotation != null) {
      componentNames = <String>[
        for (final DartObject item
            in annotation.getField('components')?.toListValue() ??
                const <DartObject>[])
          if (LibraryIndex.typeName(item) case final String name) name,
      ];
    } else {
      componentNames = const <String>[];
    }
    if (ast != null && ast.functions.isNotEmpty) {
      functionNames = ast.functions;
    } else if (annotation != null) {
      functionNames = <String>[
        for (final DartObject item
            in annotation.getField('functions')?.toListValue() ??
                const <DartObject>[])
          if (LibraryIndex.typeName(item) case final String name) name,
      ];
    } else {
      functionNames = const <String>[];
    }
    String? preambleArg;
    String? instructionsArg;
    if (annotation != null) {
      catalogId = annotation.getField('id')?.toStringValue() ?? '';
      preambleArg = annotation.getField('preamble')?.toStringValue();
      instructionsArg = annotation.getField('instructions')?.toStringValue();
      title = annotation.getField('title')?.toStringValue();
      description = annotation.getField('description')?.toStringValue();
      protocolVersion = annotation.getField('protocolVersion')?.toStringValue();
    } else if (ast != null) {
      // The constant cannot be computed — recover the arguments from the AST.
      catalogId = ast.fields['id'] as String? ?? '';
      preambleArg = ast.fields['preamble'] as String?;
      instructionsArg = ast.fields['instructions'] as String?;
      title = ast.fields['title'] as String?;
      description = ast.fields['description'] as String?;
      protocolVersion = ast.fields['protocolVersion'] as String?;
    } else {
      throw InvalidGenerationSourceError(
        'The @A2uiGenCatalog on "${definition.name}" has no readable '
        'arguments.',
        element: definition,
      );
    }
    if (preambleArg != null && instructionsArg != null) {
      throw InvalidGenerationSourceError(
        'The @A2uiGenCatalog on "${definition.name}" sets both `preamble:` and '
        '`instructions:`. D19 allows either a preamble (assembled into the full '
        'instructions) or instructions (the exact catalog text), not both.',
        element: definition,
      );
    }
    final String? preamble = preambleArg;
    // D20: annotation is the source of metadata (no getter fallback).
    final List<PropsModel> components = <PropsModel>[];
    for (final String name in componentNames) {
      final PropsModel? model = models[name];
      if (model != null) {
        components.add(model);
        continue;
      }
      // Not indexed in-library: resolve through the imports.
      final InterfaceElement? componentClass = index.findComponentClass(
        annotations,
        library,
        name,
      );
      if (componentClass == null) {
        throw InvalidGenerationSourceError(
          'The @A2uiGenCatalog on "${definition.name}" names the component '
          'entry "$name", which the library declares no @A2uiGenComponent '
          'class for.',
          element: definition,
        );
      }
      final PropsModel resolved = reader.readProps(componentClass);
      models[name] = resolved;
      components.add(resolved);
    }
    final List<FunctionModel> functions = <FunctionModel>[];
    for (final String name in functionNames) {
      final FunctionModel? model = functionModels[name];
      if (model != null) {
        functions.add(model);
        continue;
      }
      // Not indexed in-library: resolve through the imports.
      final InterfaceElement? functionClass = index.findFunctionClass(
        annotations,
        library,
        name,
      );
      if (functionClass == null) {
        throw InvalidGenerationSourceError(
          'The @A2uiGenCatalog on "${definition.name}" names the functions '
          'entry "$name", which the library declares no @A2uiGenFunction for.',
          element: definition,
        );
      }
      final FunctionModel resolved = reader.readFunction(functionClass);
      functionModels[name] = resolved;
      functions.add(resolved);
    }
    // D9 (level 2): read catalog codecs for validation (catalog membership only).
    final List<CodecRef> catalogCodecs = annotations.readCodecsList(
      definition,
      'A2uiGenCatalog',
      className: definition.name ?? '',
    );
    CodecRegistry.validateNoDuplicateCodecs(
      codecs: catalogCodecs,
      levelName: '@A2uiGenCatalog',
      ownerName: definition.name ?? '',
      element: definition,
    );

    // D9 (level 2): apply catalog codecs and enforce cross-catalog consistency.
    final Map<String, Map<String, CatalogResolution>> resolutions =
        seenByOwner ?? <String, Map<String, CatalogResolution>>{};
    final String catalogName = definition.name ?? '';
    final Set<String> visited = <String>{};
    for (final PropsModel component in components) {
      _checkCatalogCodecConsistency(
        fields: component.fields,
        ownerName: component.propsClassName,
        catalogName: catalogName,
        catalogCodecs: catalogCodecs,
        propsCodecs: component.codecs,
        seenByOwner: resolutions,
        element: definition,
        visited: visited,
      );
    }
    for (final FunctionModel function in functions) {
      _checkCatalogCodecConsistency(
        fields: function.fields,
        ownerName: function.argsClassName,
        catalogName: catalogName,
        catalogCodecs: catalogCodecs,
        propsCodecs: function.codecs,
        seenByOwner: resolutions,
        element: definition,
        visited: visited,
      );
    }

    // D19: `instructions` is the exact catalog text; `preamble` is assembled.
    final String instructions =
        instructionsArg ??
        assembleCatalogInstructions(
          preamble: preamble,
          components: components,
          functions: functions,
        );
    return CatalogModel(
      catalogId: catalogId,
      instructions: instructions,
      definitionClassName: definition.name ?? '',
      components: components,
      functions: functions,
      title: title,
      description: description,
      protocolVersion: protocolVersion,
    );
  }

  /// Applies D9 catalog-level codec resolution/consistency checks to [fields].
  static void _checkCatalogCodecConsistency({
    required List<PropFieldEntry> fields,
    required String ownerName,
    required String catalogName,
    required List<CodecRef> catalogCodecs,
    required List<CodecRef> propsCodecs,
    required Map<String, Map<String, CatalogResolution>> seenByOwner,
    required Element element,
    required Set<String> visited,
  }) {
    final String visitKey = '$catalogName::$ownerName';
    if (!visited.add(visitKey)) return;
    final Map<String, CatalogResolution> seen = seenByOwner.putIfAbsent(
      ownerName,
      () => <String, CatalogResolution>{},
    );
    final CodecRegistry registry = CodecRegistry.shipped();
    for (final PropFieldEntry field in fields) {
      final String typeKey = CodecRegistry.typeKeyOfField(field);
      final String? elementTypeKey = CodecRegistry.listElementTypeKeyOf(
        typeKey,
      );
      final ResolvedCodec resolved = registry.checkCatalogConsistencyByTypeKey(
        field: field,
        typeKey: typeKey,
        listElementTypeKey: elementTypeKey,
        propsClassName: ownerName,
        catalogName: catalogName,
        element: element,
        catalogCodecs: catalogCodecs,
        propsCodecs: propsCodecs,
        seenByTypeKey: seen,
      );
      if (resolved.kind == ResolvedCodecKind.provided &&
          resolved.codec != null) {
        // D9: apply the winning user-provided codec (level 2/3/4) so emission
        // uses it.
        field.resolvedCodec ??= resolved.codec;
      }
      final PropsModel? nested = field.nested;
      if (nested != null) {
        _checkCatalogCodecConsistency(
          fields: nested.fields,
          ownerName: nested.propsClassName,
          catalogName: catalogName,
          catalogCodecs: catalogCodecs,
          propsCodecs: nested.codecs,
          seenByOwner: seenByOwner,
          element: element,
          visited: visited,
        );
      }
    }
  }
}
