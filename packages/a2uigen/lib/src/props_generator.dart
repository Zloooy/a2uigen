/// Drives the new-mode pipeline for a whole library.
library;

import 'dart:async';

import 'package:analyzer/dart/element/element.dart';
import 'package:build/build.dart' show BuildStep;
import 'package:source_gen/source_gen.dart';

import 'annotation_checkers.dart';
import 'annotation_reader.dart';
import 'catalog_resolver.dart';
import 'code_emitter.dart';
import 'codec_registry.dart';
import 'element_reader.dart';
import 'library_index.dart';
import 'props_model.dart';
import 'props_reader.dart';
import 'schema_assembler.dart';

/// Generates the new-mode part-file library for one host library.
class PropsGenerator {
  /// Creates a generator.
  PropsGenerator();

  /// Parses annotated declarations for the AST fallback.
  final ElementReader _reader = ElementReader();

  /// The whole generated part-file body for [library]: every component chunk,
  /// then every function chunk, then the catalog registry chunk(s).
  String generateLibrary(LibraryElement library) {
    final PropsReader reader = PropsReader();
    final AnnotationReader annotations = AnnotationReader(_reader);
    final LibraryIndex index = LibraryIndex(_reader);
    final CatalogResolver catalogResolver = CatalogResolver(_reader);
    final Set<String> emitted = <String>{};

    // 1. Index the library: props classes, `@A2uiGenComponent` / `@A2uiGenFunction`
    //    implementation classes by name, catalog definitions.
    final Map<String, InterfaceElement> propsClasses =
        <String, InterfaceElement>{};
    for (final InterfaceElement klass in library.classes) {
      if (index.hasAnnotation(annotations, klass, A2uiMarker.a2uiGenProps)) {
        propsClasses[klass.name ?? ''] = klass;
      }
    }
    // The `@A2uiGenComponent` implementation classes, in declaration order.
    final List<InterfaceElement> componentClasses = <InterfaceElement>[];
    for (final InterfaceElement klass in library.classes) {
      if (!index.hasAnnotation(
        annotations,
        klass,
        A2uiMarker.a2uiGenComponent,
      )) {
        continue;
      }
      componentClasses.add(klass);
    }
    final List<InterfaceElement> catalogDefinitions = library.classes
        .where(
          (InterfaceElement klass) => index.hasAnnotation(
            annotations,
            klass,
            A2uiMarker.a2uiGenCatalog,
          ),
        )
        .toList();
    // The `@A2uiGenFunction` implementation classes, in declaration order.
    final List<InterfaceElement> functionClasses = <InterfaceElement>[];
    for (final InterfaceElement klass in library.classes) {
      if (!index.hasAnnotation(
        annotations,
        klass,
        A2uiMarker.a2uiGenFunction,
      )) {
        continue;
      }
      functionClasses.add(klass);
    }

    // 2. Read every `@A2uiGenComponent` implementation class, in declaration order.
    final List<String> chunks = <String>[];
    final Map<String, PropsModel> models = <String, PropsModel>{};
    final List<PropsModel> componentModels = <PropsModel>[];
    for (final InterfaceElement componentClass in componentClasses) {
      final PropsModel model = reader.readProps(componentClass);
      models[componentClass.name ?? ''] = model;
      componentModels.add(model);
    }

    // 3. Read every `@A2uiGenFunction` implementation class, in class declaration order.
    final Map<String, FunctionModel> functionModels = <String, FunctionModel>{};
    final List<FunctionModel> functionModelList = <FunctionModel>[];
    for (final InterfaceElement functionClass in functionClasses) {
      final FunctionModel model = reader.readFunction(functionClass);
      functionModels[functionClass.name ?? ''] = model;
      functionModelList.add(model);
    }

    // 4. Resolve @A2uiGenCatalog definitions first so catalog-level codec
    //    resolution (D9 level 2) is applied before component/function emission.
    final Map<String, Map<String, CatalogResolution>> seenByOwner =
        <String, Map<String, CatalogResolution>>{};
    final List<CatalogModel> catalogs = <CatalogModel>[];
    for (final InterfaceElement definition in catalogDefinitions) {
      catalogs.add(
        catalogResolver.readCatalog(
          definition,
          models,
          reader,
          propsClasses,
          functionModels,
          library,
          annotations,
          index,
          seenByOwner: seenByOwner,
        ),
      );
    }

    // 5. Emit components, then functions, then catalog registries. The
    //    library-wide codec dedup registry is computed first: a codec schema
    //    embedded by more than one model is recorded once as a shared catalog
    //    `$defs` entry and every use references it; single-use codecs stay
    //    inline.
    final Map<String, Object?> sharedDefs = SchemaAssembler.dedupLibrary(
      componentModels,
      functionModelList,
    );
    final CodeEmitter dedupEmitter = CodeEmitter(
      dedup: true,
      sharedDefs: sharedDefs,
    );
    for (final PropsModel model in componentModels) {
      chunks.add(dedupEmitter.emitComponent(model, emitted: emitted));
    }
    for (final FunctionModel model in functionModelList) {
      chunks.add(dedupEmitter.emitFunction(model, emitted: emitted));
    }
    for (final CatalogModel catalog in catalogs) {
      chunks.add(dedupEmitter.emitCatalog(catalog, emitted: emitted));
    }
    return chunks.join('\n\n');
  }

  /// The parsed [CatalogModel] for the `@A2uiGenCatalog`-annotated [definition].
  ///
  /// The single catalog resolver for the builder and the exporter.
  CatalogModel resolveCatalog(InterfaceElement definition) {
    return CatalogResolver(_reader).resolveCatalog(definition);
  }
}

/// The `source_gen` adapter that runs [PropsGenerator] as a build_runner builder.
class A2uiGenPropsGenerator extends Generator {
  @override
  FutureOr<String> generate(LibraryReader library, BuildStep buildStep) {
    final LibraryElement element = library.element;
    final AnnotationReader annotations = AnnotationReader(_reader);
    final LibraryIndex index = LibraryIndex(_reader);
    // Skip libraries that carry none of the new-mode *declarations*.
    final bool hasNewMode = element.classes.any(
      (InterfaceElement c) =>
          index.hasAnnotation(annotations, c, A2uiMarker.a2uiGenProps) ||
          index.hasAnnotation(annotations, c, A2uiMarker.a2uiGenComponent) ||
          index.hasAnnotation(annotations, c, A2uiMarker.a2uiGenFunction) ||
          index.hasAnnotation(annotations, c, A2uiMarker.a2uiGenCatalog),
    );
    if (!hasNewMode) return '';
    return PropsGenerator().generateLibrary(element);
  }

  /// Parses annotated declarations for the resolved-AST recognition route the
  /// gate reads.
  final ElementReader _reader = ElementReader();
}
