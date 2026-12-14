/// Reads the initializer expression of a `final` variable or getter through the
/// analyzer's element model — the fallback for `final`s `ConstantReader` cannot
/// resolve (the JSON-schema factories build their maps with spreads). Resolution
/// is by name through the referencing library's imports.
library;

import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/element.dart';

/// Resolves declaration initializers by name from a referencing library.
class ElementReader {
  /// Creates a reader. Results are cached for the reader's lifetime, which
  /// matches one `BuildStep`.
  ElementReader();

  final Map<LibraryElement, ParsedLibraryResult?> _parsedLibraries =
      <LibraryElement, ParsedLibraryResult?>{};

  /// The initializer expression of the top-level variable or (static) getter
  /// [name] visible from [fromLibrary], or `null` when none can be found.
  /// Searches [fromLibrary], then its imports, then their re-exports,
  /// transitively.
  Expression? initializerOf(String name, LibraryElement fromLibrary) {
    for (final LibraryElement library in _visibleLibraries(fromLibrary)) {
      final Expression? found = _initializerIn(library, name);
      if (found != null) return found;
    }
    return null;
  }

  /// [fromLibrary] and every library reachable from it through imports and
  /// exports, breadth-first, each visited once.
  Iterable<LibraryElement> _visibleLibraries(LibraryElement fromLibrary) sync* {
    final Set<LibraryElement> seen = <LibraryElement>{fromLibrary};
    final List<LibraryElement> queue = <LibraryElement>[fromLibrary];
    while (queue.isNotEmpty) {
      final LibraryElement library = queue.removeAt(0);
      yield library;
      for (final LibraryElement next in _directlyReachable(library)) {
        if (seen.add(next)) queue.add(next);
      }
    }
  }

  Iterable<LibraryElement> _directlyReachable(LibraryElement library) => [
    for (final LibraryImport import in library.firstFragment.libraryImports)
      if (import.importedLibrary case final LibraryElement imported) imported,
    for (final LibraryExport export in library.firstFragment.libraryExports)
      if (export.exportedLibrary case final LibraryElement exported) exported,
  ];

  Expression? _initializerIn(LibraryElement library, String name) {
    final TopLevelVariableElement? variable = library.getTopLevelVariable(name);
    if (variable != null) {
      final Expression? initializer = _declarationInitializer(variable);
      if (initializer != null) return initializer;
    }
    // Static getters live on classes, e.g. `CommonSchemasV1.dynamicStringList`.
    for (final InterfaceElement type in _declaredTypes(library)) {
      final GetterElement? staticGetter = type.getGetter(name);
      if (staticGetter != null && staticGetter.isStatic) {
        final Expression? body = _explicitGetterBody(staticGetter);
        if (body != null) return body;
      }
    }
    return null;
  }

  Iterable<InterfaceElement> _declaredTypes(LibraryElement library) => [
    ...library.classes,
    ...library.enums,
    ...library.extensionTypes,
    ...library.mixins,
  ];

  Expression? _declarationInitializer(TopLevelVariableElement variable) {
    final ParsedLibraryResult? parsed = _parsedOf(variable.library);
    if (parsed != null) {
      try {
        final FragmentDeclarationResult? declaration = parsed
            .getFragmentDeclaration(variable.firstFragment);
        if (declaration?.node case final VariableDeclaration node) {
          final Expression? initializer = node.initializer;
          if (initializer != null) return initializer;
        }
      } on Object {
        // Fall through to the constant initializer below.
      }
    }
    return variable.constantInitializer;
  }

  Expression? _explicitGetterBody(GetterElement getter) {
    if (!getter.isOriginDeclaration) return null;
    final ParsedLibraryResult? parsed = _parsedOf(getter.library);
    if (parsed == null) return null;
    try {
      final FragmentDeclarationResult? declaration = parsed
          .getFragmentDeclaration(getter.firstFragment);
      final AstNode? node = declaration?.node;
      if (node is FunctionDeclaration) {
        final FunctionBody body = node.functionExpression.body;
        if (body is ExpressionFunctionBody) return body.expression;
      }
    } on Object {
      return null;
    }
    return null;
  }

  /// The exact source text of [expression] as it appears in its source file.
  ///
  /// `Expression.toSource()` pretty-prints (normalizing spacing), so the
  /// original bytes are sliced from the parsed unit's content by offset/length.
  String verbatimSource(Expression expression) {
    final AstNode root = expression.root;
    if (root is CompilationUnit) {
      final LibraryFragment? fragment = root.declaredFragment;
      final String? content = fragment?.source.contents.data;
      if (content != null &&
          expression.offset >= 0 &&
          expression.end <= content.length) {
        return content.substring(expression.offset, expression.end);
      }
      // Parsed (non-resolved) units may not carry a declaredFragment; look up
      // the content from the parsed library results cached for this reader.
      for (final ParsedLibraryResult? parsed in _parsedLibraries.values) {
        if (parsed == null) continue;
        for (final ParsedUnitResult unit in parsed.units) {
          if (identical(unit.unit, root)) {
            final String unitContent = unit.content;
            if (expression.offset >= 0 &&
                expression.end <= unitContent.length) {
              return unitContent.substring(expression.offset, expression.end);
            }
          }
        }
      }
    }
    return expression.toSource();
  }

  /// The parsed declaration node of [element], or `null` when its library
  /// cannot be parsed.
  AstNode? declarationNode(Element element) {
    final ParsedLibraryResult? parsed = _parsedOf(element.library);
    if (parsed == null) return null;
    try {
      final AstNode? node = parsed
          .getFragmentDeclaration(element.firstFragment)
          ?.node;
      // A constructor parameter's fragment node is the enclosing
      // ConstructorDeclaration: reach into its parameter list so the
      // parameter's own metadata is visible to the AST fallback.
      if (element is FormalParameterElement && node is ConstructorDeclaration) {
        for (final FormalParameter parameter in node.parameters.parameters) {
          if (parameter.name?.lexeme == element.name) return parameter;
        }
      }
      return node;
    } on Object {
      return null;
    }
  }

  /// The parsed declaration node carrying [element]'s annotation metadata, or
  /// null. A constructor parameter's annotations may sit on either the parameter
  /// or its declared field, so the parameter node is recovered by searching the
  /// enclosing class's constructors' parameter lists by name.
  AstNode? annotationNode(Element element) {
    final AstNode? direct = declarationNode(element);
    if (element is! FormalParameterElement) return direct;
    if (direct is FormalParameter) return direct;
    final Element? owner = element.enclosingElement;
    final InterfaceElement? klass = owner is ConstructorElement
        ? owner.enclosingElement
        : null;
    final AstNode? classNode = klass == null ? null : declarationNode(klass);
    if (classNode is! ClassDeclaration) return direct;
    for (final ClassMember member in classNode.body.members) {
      if (member is ConstructorDeclaration) {
        for (final FormalParameter parameter in member.parameters.parameters) {
          if (parameter.name?.lexeme == element.name) return parameter;
        }
      }
    }
    return direct;
  }

  ParsedLibraryResult? _parsedOf(LibraryElement? library) {
    if (library == null) return null;
    if (_parsedLibraries.containsKey(library)) {
      return _parsedLibraries[library];
    }
    ParsedLibraryResult? parsed;
    try {
      final SomeParsedLibraryResult result = library.session
          .getParsedLibraryByElement(library);
      if (result case final ParsedLibraryResult parsedResult) {
        parsed = parsedResult;
      }
    } on Object {
      parsed = null;
    }
    _parsedLibraries[library] = parsed;
    return parsed;
  }
}
