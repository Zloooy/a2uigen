/// Indexes A2UI-annotated declarations in a library and reads catalog-entry
/// names from the declaration AST.
library;

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/constant/value.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:source_gen/source_gen.dart';

import 'annotation_checkers.dart';
import 'annotation_reader.dart';
import 'element_reader.dart';

/// The `@A2uiGenCatalog` arguments recovered from the declaration AST: the
/// string fields and the `components:`/`functions:` type names.
class CatalogArgs {
  final Map<String, Object?> fields = <String, Object?>{};
  final List<String> components = <String>[];
  final List<String> functions = <String>[];
}

/// Resolves annotated classes and reads catalog arguments from a library.
class LibraryIndex {
  /// Creates an index backed by [reader] for AST access.
  LibraryIndex(this._reader);

  /// Parses annotated declarations for the AST fallback.
  final ElementReader _reader;

  /// Whether [element] carries an `@[marker]` the canonical checker accepts
  /// (constant readable or not).
  bool hasAnnotation(
    AnnotationReader annotations,
    Element element,
    A2uiMarker marker,
  ) {
    final TypeChecker checker = a2uiCheckerForMarker(marker);
    if (carriesA2uiMarker(element, marker)) return true;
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

  /// The computed constant of [element]'s annotation whose type the canonical
  /// checker for [marker] accepts, or null.
  DartObject? annotationValue(Element element, A2uiMarker marker) {
    final TypeChecker checker = a2uiCheckerForMarker(marker);
    for (final ElementAnnotation meta in element.metadata.annotations) {
      final InterfaceElement? annotationClass = annotationTypeClassOf(meta);
      if (annotationClass == null || !checker.isExactly(annotationClass)) {
        continue;
      }
      final DartObject? value = meta.computeConstantValue();
      if (value != null) return value;
    }
    return null;
  }

  /// The name of the props type the `@A2uiGenComponent` class's static `build`
  /// method's third positional parameter takes, or null when the class declares
  /// no static `build` method, the signature is too short, or the parameter is
  /// not a declared interface type.
  static String? buildPropsParameterName(InterfaceElement componentClass) {
    final MethodElement? build = staticMethod(componentClass, 'build');
    if (build == null) return null;
    final List<DartType> positional = build.type.normalParameterTypes;
    if (positional.length < 3) return null;
    if (positional[2] case final InterfaceType props) {
      return props.element.name;
    }
    return null;
  }

  /// The name of the args type the `@A2uiGenFunction` class's static `call`
  /// method's first positional parameter takes, or null.
  static String? callArgsParameterName(InterfaceElement functionClass) {
    final MethodElement? call = staticMethod(functionClass, 'call');
    if (call == null) return null;
    final List<DartType> positional = call.type.normalParameterTypes;
    if (positional.isEmpty) return null;
    if (positional[0] case final InterfaceType args) {
      return args.element.name;
    }
    return null;
  }

  /// The **static** method named [methodName] declared on [klass], or null.
  static MethodElement? staticMethod(
    InterfaceElement klass,
    String methodName,
  ) {
    for (final MethodElement method in klass.methods) {
      if (method.name != methodName || !method.isStatic) continue;
      return method;
    }
    return null;
  }

  /// The name to show in the build error when [callArgsParameterName] cannot
  /// resolve the `call` method's first parameter's type.
  String? callArgsParameterNameForError(InterfaceElement functionClass) {
    final String? resolved = callArgsParameterName(functionClass);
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

  /// The name of the type [typeValue] holds (a legacy `components: [Foo]` entry),
  /// or null when the object is not a Type.
  static String? typeName(DartObject typeValue) {
    if (typeValue.toTypeValue() case final DartType type) {
      if (type case final InterfaceType interface) {
        return interface.element.name;
      }
      return type.getDisplayString();
    }
    // Fallback for a constant whose type view is unavailable.
    return typeValue.type?.element?.name;
  }

  /// The `@A2uiGenCatalog` data on [definition] read from the declaration AST.
  CatalogArgs? readCatalogAst(InterfaceElement definition) {
    final AstNode? node = _reader.declarationNode(definition);
    if (node is! ClassDeclaration) return null;
    for (final Annotation meta in node.metadata) {
      if (meta.name.name != 'A2uiGenCatalog') continue;
      final ArgumentList? arguments = meta.arguments;
      if (arguments == null) return null;
      final CatalogArgs args = CatalogArgs();
      for (final Argument argument in arguments.arguments) {
        if (argument is! NamedArgument) continue;
        final Expression value = argument.argumentExpression;
        switch (argument.name.lexeme) {
          case 'id' ||
              'preamble' ||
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
                // `Identifier` arm.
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

  /// The `@A2uiGenProps`-annotated class named [name] that [library] can see
  /// through its imports and exports, or null.
  InterfaceElement? resolveImportedProps(
    AnnotationReader annotations,
    LibraryElement library,
    String name,
  ) {
    for (final LibraryFragment fragment in library.fragments) {
      for (final LibraryImport import in fragment.libraryImports) {
        final LibraryElement? imported = import.importedLibrary;
        if (imported != null) {
          final InterfaceElement? found = findPropsClass(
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
          final InterfaceElement? found = findPropsClass(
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

  /// The `@A2uiGenProps`-annotated class named [name] in [library], or null.
  InterfaceElement? findPropsClass(
    AnnotationReader annotations,
    LibraryElement library,
    String name,
  ) {
    for (final InterfaceElement klass in library.classes) {
      if (klass.name != name) continue;
      if (hasAnnotation(annotations, klass, A2uiMarker.a2uiGenProps)) {
        return klass;
      }
    }
    return null;
  }

  /// The `@A2uiGenComponent`-annotated implementation class named [name] that
  /// [library] can see in its own declarations or through its imports/exports.
  InterfaceElement? findComponentClass(
    AnnotationReader annotations,
    LibraryElement library,
    String name,
  ) {
    InterfaceElement? inLibrary(LibraryElement candidate) {
      for (final InterfaceElement klass in candidate.classes) {
        if (klass.name != name) continue;
        if (hasAnnotation(annotations, klass, A2uiMarker.a2uiGenComponent)) {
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
  /// [library] can see in its own declarations or through its imports/exports.
  InterfaceElement? findFunctionClass(
    AnnotationReader annotations,
    LibraryElement library,
    String name,
  ) {
    InterfaceElement? inLibrary(LibraryElement candidate) {
      for (final InterfaceElement klass in candidate.classes) {
        if (klass.name != name) continue;
        if (hasAnnotation(annotations, klass, A2uiMarker.a2uiGenFunction)) {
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

  static String _declaredTypeName(TypeAnnotation? type) {
    return switch (type) {
      final NamedType named => named.name.lexeme,
      _ => '',
    };
  }

  static bool _looksLikeClassName(String name) =>
      RegExp(r'^[A-Z][A-Za-z0-9_]*$').hasMatch(name);

  static String? _propertyAccessTargetName(PropertyAccess access) {
    return switch (access.target) {
      final PrefixedIdentifier prefixed => prefixed.identifier.name,
      final Identifier identifier => identifier.name,
      _ => null,
    };
  }

  static String? _instanceClassName(InstanceCreationExpression instance) {
    final name = instance.constructorName.type.name;
    return name.lexeme.isEmpty ? null : name.lexeme;
  }
}
