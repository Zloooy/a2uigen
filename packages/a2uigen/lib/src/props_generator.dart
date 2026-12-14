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
    final CodeEmitter emitter = CodeEmitter();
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
    // The `@A2uiGenComponent` implementation classes, in declaration order. A class
    // whose static `build` method's props parameter does not name a declared
    // `@A2uiGenProps` class is skipped here (not a new-mode component).
    final List<InterfaceElement> componentClasses = <InterfaceElement>[];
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
      final String? propsName = LibraryIndex.buildPropsParameterName(
        componentClass,
      );
      // Defensive: the index loop above only keeps classes whose props parameter
      // names a declared `@A2uiGenProps` class.
      if (propsName == null || !propsClasses.containsKey(propsName)) {
        throw InvalidGenerationSourceError(
          'The @A2uiGenComponent class "${componentClass.name}" takes a props '
          'type named "$propsName", which the library declares no @A2uiGenProps '
          'class for.',
          element: componentClass,
        );
      }
      final PropsModel model = reader.readProps(componentClass);
      models[componentClass.name ?? ''] = model;
      componentModels.add(model);
    }

    // 3. Read every `@A2uiGenFunction` implementation class paired with its args
    //    class, in class declaration order.
    final Map<String, FunctionModel> functionModels = <String, FunctionModel>{};
    final List<FunctionModel> functionModelList = <FunctionModel>[];
    for (final InterfaceElement functionClass in functionClasses) {
      final String? argsName = LibraryIndex.callArgsParameterName(
        functionClass,
      );
      final InterfaceElement? argsClass = argsName == null
          ? null
          : (propsClasses[argsName] ??
                index.resolveImportedProps(annotations, library, argsName));
      if (argsClass == null) {
        throw InvalidGenerationSourceError(
          'The @A2uiGenFunction class "${functionClass.name}" takes the args '
          'class "${index.callArgsParameterNameForError(functionClass)}", which the '
          'library declares no @A2uiGenProps class for.',
          element: functionClass,
        );
      }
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

    // 5. Emit components, then functions, then catalog registries.
    for (final PropsModel model in componentModels) {
      chunks.add(emitter.emitComponent(model, emitted: emitted));
    }
    for (final FunctionModel model in functionModelList) {
      chunks.add(emitter.emitFunction(model, emitted: emitted));
    }
    for (final CatalogModel catalog in catalogs) {
      chunks.add(emitter.emitCatalog(catalog, emitted: emitted));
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
