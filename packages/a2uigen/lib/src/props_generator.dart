/// Drives the new-mode pipeline for a whole library.
///
/// [PropsGenerator.generateLibrary] indexes the `@A2uiGenComponent`-annotated
/// implementation classes, reads each one's props class off its static `build`
/// method through [PropsReader], emits every component chunk through
/// [CodeEmitter], then indexes the `@A2uiGenFunction` classes, emits the function
/// chunks, and appends the `@A2uiGenCatalog` registry chunk(s). Annotations are
/// recognized through the canonical-URI [TypeChecker]s in
/// `annotation_checkers.dart`.
library;

import 'dart:async';

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/constant/value.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:build/build.dart' show BuildStep;
import 'package:source_gen/source_gen.dart';

import 'annotation_checkers.dart';
import 'annotation_reader.dart';
import 'code_emitter.dart';
import 'element_reader.dart';
import 'props_model.dart';
import 'props_reader.dart';

/// Generates the new-mode part-file library for one host library.
class PropsGenerator {
  /// Creates a generator.
  PropsGenerator();

  /// Parses annotated declarations for the AST fallback (the route
  /// `props_reader.dart` takes when an annotation's constant cannot be computed).
  final ElementReader _reader = ElementReader();

  /// The whole generated part-file body for [library]: every component chunk,
  /// then every function chunk, then the catalog registry chunk(s).
  ///
  /// Throws [InvalidGenerationSourceError] when an `@A2uiGenCatalog` names a
  /// `components:` / `functions:` entry that resolves to no annotated class, or
  /// an `@A2uiGenFunction` class's `call` method args class cannot be resolved.
  String generateLibrary(LibraryElement library) {
    final PropsReader reader = PropsReader();
    final CodeEmitter emitter = CodeEmitter();
    final Set<String> emitted = <String>{};
    // Resolves the declaration ASTs the annotation recognizers read through.
    final AnnotationReader annotations = AnnotationReader(_reader);

    // 1. Index the library: props classes, `@A2uiGenComponent` / `@A2uiGenFunction`
    //    implementation classes by name, catalog definitions.
    final Map<String, InterfaceElement> propsClasses =
        <String, InterfaceElement>{};
    for (final InterfaceElement klass in library.classes) {
      if (_hasAnnotation(annotations, klass, 'A2uiGenProps')) {
        propsClasses[klass.name ?? ''] = klass;
      }
    }
    // The `@A2uiGenComponent` implementation classes, in declaration order. A class
    // whose static `build` method's props parameter does not name a declared
    // `@A2uiGenProps` class is skipped here (not a new-mode component); the pairing
    // step below fails the build for a genuine misconfiguration.
    final List<InterfaceElement> componentClasses = <InterfaceElement>[];
    for (final InterfaceElement klass in library.classes) {
      if (!_hasAnnotation(annotations, klass, 'A2uiGenComponent')) continue;
      final String? propsName = _buildPropsParameterName(klass);
      if (propsName == null || !propsClasses.containsKey(propsName)) continue;
      componentClasses.add(klass);
    }
    final List<InterfaceElement> catalogDefinitions = library.classes
        .where(
          (InterfaceElement klass) =>
              _hasAnnotation(annotations, klass, 'A2uiGenCatalog'),
        )
        .toList();
    // The `@A2uiGenFunction` implementation classes, in declaration order. Unlike a
    // component class, an annotated function class is *not* skipped for having an
    // unresolvable args type — the pairing step fails the build for that.
    final List<InterfaceElement> functionClasses = <InterfaceElement>[];
    for (final InterfaceElement klass in library.classes) {
      if (!_hasAnnotation(annotations, klass, 'A2uiGenFunction')) continue;
      functionClasses.add(klass);
    }

    // 2. Emit every `@A2uiGenComponent` implementation class, in declaration order.
    final List<String> chunks = <String>[];
    final Map<String, PropsModel> models = <String, PropsModel>{};
    for (final InterfaceElement componentClass in componentClasses) {
      final String? propsName = _buildPropsParameterName(componentClass);
      // Defensive: the index loop above only keeps classes whose props parameter
      // names a declared `@A2uiGenProps` class, so this is the only reachable
      // failure — a genuine new-mode misconfiguration.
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
      chunks.add(emitter.emitComponent(model, emitted: emitted));
    }

    // 3. Emit every `@A2uiGenFunction` implementation class paired with its args
    //    class, in class declaration order — AFTER the component chunks and
    //    before the catalog chunk. The `call` method's first parameter names the
    //    args class; it resolves in-library first, then through imports/exports.
    //    A class whose parameter names no such class fails the build.
    final Map<String, FunctionModel> functionModels = <String, FunctionModel>{};
    for (final InterfaceElement functionClass in functionClasses) {
      final String? argsName = _callArgsParameterName(functionClass);
      final InterfaceElement? argsClass = argsName == null
          ? null
          : (propsClasses[argsName] ??
                _resolveImportedProps(annotations, library, argsName));
      if (argsClass == null) {
        throw InvalidGenerationSourceError(
          'The @A2uiGenFunction class "${functionClass.name}" takes the args '
          'class "${_callArgsParameterNameForError(functionClass)}", which the '
          'library declares no @A2uiGenProps class for.',
          element: functionClass,
        );
      }
      final FunctionModel model = reader.readFunction(functionClass);
      functionModels[functionClass.name ?? ''] = model;
      chunks.add(emitter.emitFunction(model, emitted: emitted));
    }

    // 4. Append the @A2uiGenCatalog registry chunk(s).
    for (final InterfaceElement definition in catalogDefinitions) {
      final CatalogModel catalog = _readCatalog(
        definition,
        models,
        reader,
        propsClasses,
        functionModels,
        library,
        annotations,
      );
      chunks.add(emitter.emitCatalog(catalog, emitted: emitted));
    }
    return chunks.join('\n\n');
  }

  // ---------------------------------------------------------------------------
  // Catalog resolution
  // ---------------------------------------------------------------------------

  /// The parsed [CatalogModel] for the `@A2uiGenCatalog`-annotated [definition],
  /// the reader-side test surface the catalog-metadata contract pins. Resolves
  /// component/function entries through the definition's own library, the same
  /// route the generation pipeline takes.
  CatalogModel readCatalogForTest(InterfaceElement definition) {
    final PropsReader reader = PropsReader();
    final AnnotationReader annotations = AnnotationReader(_reader);
    final LibraryElement library = definition.library;
    final Map<String, PropsModel> models = <String, PropsModel>{};
    final Map<String, FunctionModel> functionModels = <String, FunctionModel>{};
    final Map<String, InterfaceElement> propsClasses =
        <String, InterfaceElement>{};
    for (final InterfaceElement klass in library.classes) {
      if (_hasAnnotation(annotations, klass, 'A2uiGenProps')) {
        propsClasses[klass.name ?? ''] = klass;
      }
    }
    for (final InterfaceElement klass in library.classes) {
      if (!_hasAnnotation(annotations, klass, 'A2uiGenComponent')) continue;
      final String? propsName = _buildPropsParameterName(klass);
      if (propsName == null || !propsClasses.containsKey(propsName)) continue;
      models[klass.name ?? ''] = reader.readProps(klass);
    }
    for (final InterfaceElement klass in library.classes) {
      if (!_hasAnnotation(annotations, klass, 'A2uiGenFunction')) continue;
      final String? argsName = _callArgsParameterName(klass);
      final InterfaceElement? argsClass = argsName == null
          ? null
          : (propsClasses[argsName] ??
                _resolveImportedProps(annotations, library, argsName));
      if (argsClass == null) continue;
      functionModels[klass.name ?? ''] = reader.readFunction(klass);
    }
    return _readCatalog(
      definition,
      models,
      reader,
      propsClasses,
      functionModels,
      library,
      annotations,
    );
  }

  /// The [CatalogModel] for the `@A2uiGenCatalog`-annotated [definition]. Each
  /// `components:` / `functions:` entry names an implementation class and
  /// resolves to the model indexed for that class (keyed by class name), so the
  /// registries follow the annotation's order. A class not indexed in-library is
  /// resolved through the library's imports; an entry naming no annotated class
  /// anywhere visible fails the build naming the entry.
  CatalogModel _readCatalog(
    InterfaceElement definition,
    Map<String, PropsModel> models,
    PropsReader reader,
    Map<String, InterfaceElement> propsClasses,
    Map<String, FunctionModel> functionModels,
    LibraryElement library,
    AnnotationReader annotations,
  ) {
    final DartObject? annotation = _annotationValue(
      definition,
      'A2uiGenCatalog',
    );
    String catalogId;
    String instructions;
    String? title;
    String? description;
    String? protocolVersion;
    List<String> componentNames;
    List<String> functionNames;
    // Prefer the AST spelling of `components:`/`functions:` when readable: a bare
    // identifier in a constant list is an error constant, and the AST route is
    // also the ONLY route that works for a `<Class>.spec` entry (the constant
    // route folds `TableComponent.spec` to a `ComponentSpec` DartObject, so
    // [_typeName] would yield the marker name, not the class).
    final _CatalogArgs? ast = _readCatalogAst(definition);
    if (ast != null && ast.components.isNotEmpty) {
      componentNames = ast.components;
    } else if (annotation != null) {
      componentNames = <String>[
        for (final DartObject item
            in annotation.getField('components')?.toListValue() ??
                const <DartObject>[])
          if (_typeName(item) case final String name) name,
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
          if (_typeName(item) case final String name) name,
      ];
    } else {
      functionNames = const <String>[];
    }
    if (annotation != null) {
      catalogId = annotation.getField('id')?.toStringValue() ?? '';
      instructions = annotation.getField('instructions')?.toStringValue() ?? '';
      title = annotation.getField('title')?.toStringValue();
      description = annotation.getField('description')?.toStringValue();
      protocolVersion = annotation.getField('protocolVersion')?.toStringValue();
    } else if (ast != null) {
      // The constant cannot be computed — recover the arguments from the AST.
      catalogId = ast.fields['id'] as String? ?? '';
      instructions = ast.fields['instructions'] as String? ?? '';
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
    // Metadata source-of-truth: annotation primary, literal definition-class
    // getters fallback (AST/element model only, never executed), per field.
    title ??= _readLiteralStringGetter(definition, 'title');
    description ??= _readLiteralStringGetter(definition, 'description');
    protocolVersion ??= _readLiteralProtocolVersionGetter(definition);
    final List<PropsModel> components = <PropsModel>[];
    for (final String name in componentNames) {
      final PropsModel? model = models[name];
      if (model != null) {
        components.add(model);
        continue;
      }
      // Not indexed in-library: resolve through the imports so a component
      // declared in an imported file still registers; an entry naming no
      // `@A2uiGenComponent` class anywhere visible fails the build naming it.
      final InterfaceElement? componentClass = _findComponentClass(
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
      // Not indexed in-library: resolve through the imports so a function
      // declared in an imported file still registers; an entry naming no
      // `@A2uiGenFunction` class anywhere visible fails the build naming it.
      final InterfaceElement? functionClass = _findFunctionClass(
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

  /// The `@A2uiGenProps`-annotated class named [name] that [library] can see through
  /// its imports and exports, or null. This is how a catalog definition in one
  /// file resolves a props class declared in another it merely imports: the host
  /// library's [LibraryElement.classes] only lists its *own* declarations, so the
  /// name is looked up in each visible library's declarations instead.
  InterfaceElement? _resolveImportedProps(
    AnnotationReader annotations,
    LibraryElement library,
    String name,
  ) {
    for (final LibraryFragment fragment in library.fragments) {
      for (final LibraryImport import in fragment.libraryImports) {
        final LibraryElement? imported = import.importedLibrary;
        if (imported != null) {
          final InterfaceElement? found = _findPropsClass(
            annotations,
            imported,
            name,
          );
          if (found != null) return found;
        }
      }
      for (final LibraryExport export in fragment.libraryExports) {
        final LibraryElement? exported = export.exportedLibrary;
        if (exported != null) {
          final InterfaceElement? found = _findPropsClass(
            annotations,
            exported,
            name,
          );
          if (found != null) return found;
        }
      }
    }
    return null;
  }

  InterfaceElement? _findPropsClass(
    AnnotationReader annotations,
    LibraryElement library,
    String name,
  ) {
    for (final InterfaceElement klass in library.classes) {
      if (klass.name != name) continue;
      if (_hasAnnotation(annotations, klass, 'A2uiGenProps')) return klass;
    }
    return null;
  }

  /// The `@A2uiGenComponent`-annotated implementation class named [name] that
  /// [library] can see in its own declarations or through its imports and
  /// exports, or null. This is how a catalog definition registers a component
  /// declared in another file it merely imports.
  InterfaceElement? _findComponentClass(
    AnnotationReader annotations,
    LibraryElement library,
    String name,
  ) {
    InterfaceElement? inLibrary(LibraryElement candidate) {
      for (final InterfaceElement klass in candidate.classes) {
        if (klass.name != name) continue;
        if (_hasAnnotation(annotations, klass, 'A2uiGenComponent')) {
          return klass;
        }
      }
      return null;
    }

    final InterfaceElement? own = inLibrary(library);
    if (own != null) return own;
    for (final LibraryFragment fragment in library.fragments) {
      for (final LibraryImport import in fragment.libraryImports) {
        final InterfaceElement? found = import.importedLibrary == null
            ? null
            : inLibrary(import.importedLibrary!);
        if (found != null) return found;
      }
      for (final LibraryExport export in fragment.libraryExports) {
        final InterfaceElement? found = export.exportedLibrary == null
            ? null
            : inLibrary(export.exportedLibrary!);
        if (found != null) return found;
      }
    }
    return null;
  }

  /// The `@A2uiGenFunction`-annotated implementation class named [name] that
  /// [library] can see in its own declarations or through its imports and
  /// exports, or null.
  InterfaceElement? _findFunctionClass(
    AnnotationReader annotations,
    LibraryElement library,
    String name,
  ) {
    InterfaceElement? inLibrary(LibraryElement candidate) {
      for (final InterfaceElement klass in candidate.classes) {
        if (klass.name != name) continue;
        if (_hasAnnotation(annotations, klass, 'A2uiGenFunction')) return klass;
      }
      return null;
    }

    final InterfaceElement? own = inLibrary(library);
    if (own != null) return own;
    for (final LibraryFragment fragment in library.fragments) {
      for (final LibraryImport import in fragment.libraryImports) {
        final InterfaceElement? found = import.importedLibrary == null
            ? null
            : inLibrary(import.importedLibrary!);
        if (found != null) return found;
      }
      for (final LibraryExport export in fragment.libraryExports) {
        final InterfaceElement? found = export.exportedLibrary == null
            ? null
            : inLibrary(export.exportedLibrary!);
        if (found != null) return found;
      }
    }
    return null;
  }

  // ---------------------------------------------------------------------------
  // Annotation reading (canonical-URI checkers)
  // ---------------------------------------------------------------------------

  /// The computed constant of [element]'s annotation whose type the canonical
  /// checker for [annotation] accepts, or null when the element does not carry it.
  static DartObject? _annotationValue(Element element, String annotation) {
    final TypeChecker? checker = a2uiCheckerFor(annotation);
    if (checker == null) return null;
    for (final ElementAnnotation meta in element.metadata.annotations) {
      final InterfaceElement? marker = annotationTypeClassOf(meta);
      if (marker == null || !checker.isExactly(marker)) continue;
      final DartObject? value = meta.computeConstantValue();
      if (value != null) return value;
    }
    return null;
  }

  /// Whether [element] carries an `@[annotation]` the canonical checker accepts
  /// (constant readable or not). Recognition goes through the element model's
  /// routes plus [AnnotationReader.resolvedAnnotationClassOf] — the route a
  /// NON-`const` annotation application rides when the element getter comes back
  /// empty. A checker-only loop would mis-index every fixture that rides the
  /// AST-fold trigger.
  bool _hasAnnotation(
    AnnotationReader annotations,
    Element element,
    String annotation,
  ) {
    final TypeChecker? checker = a2uiCheckerFor(annotation);
    if (checker == null) return false;
    if (carriesA2uiMarker(element, annotation)) return true;
    final List<ElementAnnotation> elementAnnotations =
        element.metadata.annotations;
    for (int i = 0; i < elementAnnotations.length; i++) {
      final InterfaceElement? klass = annotations.resolvedAnnotationClassOf(
        element,
        i,
      );
      if (klass != null && checker.isExactly(klass)) return true;
    }
    return false;
  }

  /// The name of the props type the `@A2uiGenComponent` class's static `build`
  /// method's third positional parameter takes, or null when the class declares
  /// no static `build` method, the signature is too short, **or** the parameter
  /// is not a declared interface type. Callers treat null as "not a new-mode
  /// component class" and skip it.
  static String? _buildPropsParameterName(InterfaceElement componentClass) {
    final MethodElement? build = _staticMethod(componentClass, 'build');
    if (build == null) return null;
    final List<DartType> positional = build.type.normalParameterTypes;
    if (positional.length < 3) return null;
    if (positional[2] case final InterfaceType props) {
      return props.element.name;
    }
    return null;
  }

  /// The name of the args type the `@A2uiGenFunction` class's static `call` method's
  /// first positional parameter takes, or null when the class declares no static
  /// `call` method, the signature is too short, **or** the parameter is not a
  /// declared interface type. The pairing step treats null as "no resolvable args
  /// class" and fails the build naming the class (via
  /// [_callArgsParameterNameForError]).
  static String? _callArgsParameterName(InterfaceElement functionClass) {
    final MethodElement? call = _staticMethod(functionClass, 'call');
    if (call == null) return null;
    final List<DartType> positional = call.type.normalParameterTypes;
    if (positional.isEmpty) return null;
    if (positional[0] case final InterfaceType args) {
      return args.element.name;
    }
    return null;
  }

  /// The **static** method named [methodName] declared on [klass], or null when
  /// the class declares no such method or declares it as an instance method. The
  /// indexing route only needs the method's shape, so an instance method reads as
  /// "not a new-mode class" here; the reader's validator fails the build for it.
  static MethodElement? _staticMethod(
    InterfaceElement klass,
    String methodName,
  ) {
    for (final MethodElement method in klass.methods) {
      if (method.name != methodName || !method.isStatic) continue;
      return method;
    }
    return null;
  }

  /// The name to show in the build error when [_callArgsParameterName] cannot
  /// resolve the `call` method's first parameter's type. When the declared type is
  /// an error type, the name is recovered from the declaration AST so the build
  /// error can name the missing args class. Only a simple capitalized identifier
  /// is recovered. Error-message path only.
  String? _callArgsParameterNameForError(InterfaceElement functionClass) {
    final String? resolved = _callArgsParameterName(functionClass);
    if (resolved != null) return resolved;
    final AstNode? node = _reader.declarationNode(functionClass);
    if (node is ClassDeclaration) {
      for (final ClassMember member in node.body.members) {
        if (member is! MethodDeclaration) continue;
        if (member.name.lexeme != 'call') continue;
        final FormalParameterList? params = member.parameters;
        if (params != null) {
          for (final FormalParameter parameter in params.parameters) {
            if (parameter.isRequiredPositional ||
                parameter.isOptionalPositional) {
              final String declared = _declaredTypeName(parameter.type);
              return _looksLikeClassName(declared) ? declared : null;
            }
          }
        }
      }
    }
    return null;
  }

  /// The written spelling of a type annotation reduced to a bare identifier:
  /// `MissingArgs` → `MissingArgs`; `MissingArgs?` → `MissingArgs`; a qualified
  /// (`a.B`) or generic (`B<T>`) annotation yields its head token. A function type
  /// or missing annotation yields `''`, which the capitalized-name guard rejects.
  static String _declaredTypeName(TypeAnnotation? type) {
    return switch (type) {
      final NamedType named => named.name.lexeme,
      _ => '',
    };
  }

  /// Whether [name] is a simple capitalized Dart class-name identifier.
  static bool _looksLikeClassName(String name) =>
      RegExp(r'^[A-Z][A-Za-z0-9_]*$').hasMatch(name);

  /// The name of the type [typeValue] holds (a legacy `components: [Foo]` entry),
  /// or null when the object is not a Type. NOT the route for a `<Class>.spec`
  /// entry: that folds to a `ComponentSpec`/`FunctionSpec` instance whose type
  /// element is named after the marker, so the class is unrecoverable from the
  /// value — the AST route ([_readCatalogAst]) reads the selector target instead.
  static String? _typeName(DartObject typeValue) {
    if (typeValue.toTypeValue() case final DartType type) {
      if (type case final InterfaceType interface) {
        return interface.element.name;
      }
      return type.getDisplayString();
    }
    // Fallback for a constant whose type view is unavailable.
    return typeValue.type?.element?.name;
  }

  /// The `@A2uiGenCatalog` data on [definition] read from the declaration AST — the
  /// route for the `<Class>.spec` catalog entries, and the fallback when the
  /// constant cannot be computed. The AST route is the LIVE one for `.spec`
  /// entries (the constant route folds `Foo.spec` to a marker-typed DartObject,
  /// so [_typeName] cannot recover the class); `_readCatalog` prefers these AST
  /// names whenever the list is non-empty.
  _CatalogArgs? _readCatalogAst(InterfaceElement definition) {
    final AstNode? node = _reader.declarationNode(definition);
    if (node is! ClassDeclaration) return null;
    for (final Annotation meta in node.metadata) {
      if (meta.name.name != 'A2uiGenCatalog') continue;
      final ArgumentList? arguments = meta.arguments;
      if (arguments == null) return null;
      final _CatalogArgs args = _CatalogArgs();
      for (final Argument argument in arguments.arguments) {
        if (argument is! NamedArgument) continue;
        final Expression value = argument.argumentExpression;
        switch (argument.name.lexeme) {
          case 'id' ||
              'instructions' ||
              'title' ||
              'description' ||
              'protocolVersion':
            if (value is StringLiteral) {
              args.fields[argument.name.lexeme] = value.stringValue;
            }
          case 'components' || 'functions':
            if (value is ListLiteral) {
              final List<String> target = argument.name.lexeme == 'components'
                  ? args.components
                  : args.functions;
              for (final CollectionElement element in value.elements) {
                // An entry is a `.spec` property access on the implementation
                // class (`TableComponent.spec`). `PrefixedIdentifier implements
                // Identifier`, so this arm MUST come before the generic
                // `Identifier` arm. The bare `Identifier` arm stays as a fallback
                // for a fixture that lists class literals directly, and the
                // `InstanceCreationExpression` arm for a legacy `Foo()` entry.
                final String? name = switch (element) {
                  final PrefixedIdentifier prefixed
                      when prefixed.identifier.name == 'spec' =>
                    prefixed.prefix.name,
                  final PropertyAccess access
                      when access.propertyName.name == 'spec' =>
                    _propertyAccessTargetName(access),
                  final Identifier identifier => identifier.name,
                  final InstanceCreationExpression instance =>
                    _instanceClassName(instance),
                  _ => null,
                };
                if (name != null) target.add(name);
              }
            }
          default:
            break;
        }
      }
      return args;
    }
    return null;
  }

  /// The class name a `.spec` catalog entry targets when spelled as a
  /// `PropertyAccess` (`Foo.spec` not folded into a `PrefixedIdentifier`, or a
  /// qualified `p.Foo.spec`): the target's trailing identifier, so `p.Foo.spec`
  /// yields `Foo`. Null when the target is not an identifier.
  static String? _propertyAccessTargetName(PropertyAccess access) {
    return switch (access.target) {
      final PrefixedIdentifier prefixed => prefixed.identifier.name,
      final Identifier identifier => identifier.name,
      _ => null,
    };
  }

  /// The class name an `InstanceCreationExpression` catalog entry constructs:
  /// `Foo()` / `const Foo()` yield `Foo`, and a prefixed `p.Foo()` yields the
  /// trailing `Foo`. Null when the constructor's type is missing.
  static String? _instanceClassName(InstanceCreationExpression instance) {
    final name = instance.constructorName.type.name;
    return name.lexeme.isEmpty ? null : name.lexeme;
  }

  /// The literal String value returned by a definition-class getter named
  /// [name], or null when absent or not a foldable literal. Read through the
  /// declaration AST / element model only; user code is never executed.
  String? _readLiteralStringGetter(InterfaceElement definition, String name) {
    final Expression? expression = _literalGetterExpression(definition, name);
    if (expression is! StringLiteral) return null;
    return expression.stringValue;
  }

  /// The literal protocol version returned by a definition-class getter named
  /// `protocolVersion`, folded to a semver string like `'1.0'`. Recognizes the
  /// `A2uiProtocolVersion.v1_0` enum-constant shape structurally by declared
  /// class name and member name. Non-literal getters are not guessed.
  String? _readLiteralProtocolVersionGetter(InterfaceElement definition) {
    final Expression? expression = _literalGetterExpression(
      definition,
      'protocolVersion',
    );
    if (expression == null) return null;
    if (expression is StringLiteral) return expression.stringValue;
    final (String? className, String? memberName) = switch (expression) {
      final PrefixedIdentifier id => (id.prefix.name, id.identifier.name),
      final PropertyAccess access when access.target is SimpleIdentifier => (
        (access.target as SimpleIdentifier).name,
        access.propertyName.name,
      ),
      _ => (null, null),
    };
    if (className != 'A2uiProtocolVersion' || memberName == null) return null;
    // Structural fold by declared class name + member name: v1_0 -> 1.0.
    final RegExpMatch? match = RegExp(r'^v(\d+)_(\d+)$').firstMatch(memberName);
    if (match == null) return null;
    return '${match.group(1)}.${match.group(2)}';
  }

  /// The expression body of a getter named [name] declared on [definition], or
  /// null when the getter is absent, not an expression-bodied getter, or
  /// otherwise not a simple literal candidate. Block-bodied getters (including
  /// `=>`-less bodies) return null so user code is never executed or guessed.
  Expression? _literalGetterExpression(
    InterfaceElement definition,
    String name,
  ) {
    final AstNode? node = _reader.declarationNode(definition);
    if (node is! ClassDeclaration) return null;
    for (final ClassMember member in node.body.members) {
      if (member is! MethodDeclaration) continue;
      if (!member.isGetter || member.name.lexeme != name) continue;
      final FunctionBody body = member.body;
      if (body is! ExpressionFunctionBody) return null;
      return body.expression;
    }
    return null;
  }
}

/// The `@A2uiGenCatalog` arguments recovered from the declaration AST: the
/// `id`/`instructions` string fields and the `components:`/`functions:` type
/// names.
class _CatalogArgs {
  final Map<String, Object?> fields = <String, Object?>{};
  final List<String> components = <String>[];
  final List<String> functions = <String>[];
}

/// The `source_gen` adapter that runs [PropsGenerator] as a build_runner builder.
class A2uiGenPropsGenerator extends Generator {
  @override
  FutureOr<String> generate(LibraryReader library, BuildStep buildStep) {
    final LibraryElement element = library.element;
    final AnnotationReader annotations = AnnotationReader(_reader);
    // Skip libraries that carry none of the new-mode *declarations*, so
    // PartBuilder emits no output for them. The gate scans `element.classes` for
    // the four new-mode annotations; a stray top-level `@A2uiGenComponent`/
    // `@A2uiGenFunction` *function* does NOT count.
    final bool hasNewMode = element.classes.any(
      (InterfaceElement c) =>
          _has(annotations, c, 'A2uiGenProps') ||
          _has(annotations, c, 'A2uiGenComponent') ||
          _has(annotations, c, 'A2uiGenFunction') ||
          _has(annotations, c, 'A2uiGenCatalog'),
    );
    if (!hasNewMode) return '';
    return PropsGenerator().generateLibrary(element);
  }

  /// Parses annotated declarations for the resolved-AST recognition route the
  /// gate reads.
  final ElementReader _reader = ElementReader();

  static bool _has(
    AnnotationReader annotations,
    Element element,
    String annotation,
  ) {
    final TypeChecker? checker = a2uiCheckerFor(annotation);
    if (checker == null) return false;
    if (carriesA2uiMarker(element, annotation)) return true;
    final List<ElementAnnotation> elementAnnotations =
        element.metadata.annotations;
    for (int i = 0; i < elementAnnotations.length; i++) {
      final InterfaceElement? klass = annotations.resolvedAnnotationClassOf(
        element,
        i,
      );
      if (klass != null && checker.isExactly(klass)) return true;
    }
    return false;
  }
}
