/// Structural annotation matching for the props pipeline: reads the
/// `@A2uiGenComponent` / `@A2uiGenFunction` / `@A2uiGenProp` / marker annotations off
/// elements through the canonical-URI [TypeChecker]s in
/// `annotation_checkers.dart` — the annotation's *type* decides, never its
/// written name — through the constant route first and the declaration-AST
/// route when the checker matched but the constant cannot be computed.
///
/// [rejectForeignA2uiAnnotations] fails the build for a same-named annotation
/// from a foreign library or a genuinely unresolvable annotation class. All
/// declaration nodes come through [ElementReader].
library;

import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/constant/value.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:collection/collection.dart';
import 'package:meta/meta.dart' show internal;
import 'package:source_gen/source_gen.dart';

import 'annotation_checkers.dart';
import 'const_eval.dart';
import 'element_reader.dart';
import 'props_model.dart' show A2uiReturnType, AllowedCallers, PropFieldEntry;

/// The arguments of an annotation read off the declaration AST: named arguments
/// by name and positional arguments in order. [expressions] keeps the *unparsed*
/// named-argument expressions for fields a constant fold cannot represent (enum
/// constants such as `returnType: A2uiReturnType.string`). Internal to the
/// package via `@internal`.
@internal
class AnnotationArgs {
  const AnnotationArgs(
    this.fields,
    this.positional, {
    this.expressions = const <String, Expression>{},
  });

  final Map<String, Object?> fields;
  final List<Object?> positional;
  final Map<String, Expression> expressions;

  /// The named argument [name]'s expression, for a field whose value is not
  /// constant-foldable (an enum constant).
  Expression? named(String name) => expressions[name];

  /// The named argument [name]'s `A2uiGenScalar` spelling on the AST fallback route
  /// — the `bar` of `A2uiGenScalar.bar`, recognized structurally — folded to the
  /// plain JSON type string it carries, or null when absent or foreign.
  String? scalar(String name) {
    final String? member = scalarMemberFromExpression(named(name));
    return ScalarCarrier.values
        .where((ScalarCarrier value) => value.name == member)
        .map((ScalarCarrier value) => value.wire)
        .firstOrNull;
  }

  /// The named argument [name]'s `A2uiGenFormat` spelling on the AST fallback route
  /// — the `bar` of `A2uiGenFormat.bar`, recognized structurally — folded to the
  /// JSON Schema wire spelling it carries, or null when absent or foreign.
  String? format(String name) =>
      formatWire(formatMemberFromExpression(named(name)));

  /// The named argument [name]'s `List<A2uiGenRef>` literal on the AST fallback
  /// route folded to the plain wire-form `{'$ref': target}` member list, or null
  /// when absent or not a list literal. An `A2uiGenRef.def(...)` creation folds
  /// through [refFromExpression]; a named constant resolves through the element
  /// model. Any other member — and a malformed ref — fails the build naming
  /// [fieldName].
  List<Object?>? refs(String name, String fieldName) =>
      refListFromExpression(named(name), fieldName);
}

/// The `@A2uiGenFunction` data read off the annotated implementation class.
@internal
class FunctionAnnotation {
  const FunctionAnnotation({
    required this.name,
    required this.returnType,
    required this.description,
    required this.allowedCallers,
    required this.requiresUserActivation,
  });

  final String? name;

  /// The annotation's `returnType:` as spelled, or null when the argument is
  /// absent (or folds to nothing: a member the published vocabulary does not
  /// declare, or one spelled for a foreign enum class). `PropsReader` treats a
  /// null as "infer it from the body's Dart signature".
  final A2uiReturnType? returnType;
  final String? description;
  final AllowedCallers? allowedCallers;
  final bool? requiresUserActivation;
}

/// The `@A2uiGenComponent` data read off the annotated implementation class.
@internal
class ComponentAnnotation {
  const ComponentAnnotation({
    required this.name,
    this.description,
    required this.allowedParents,
    required this.allowedChildren,
    this.validate,
  });

  final String? name;
  final String? description;
  final List<String>? allowedParents;
  final List<String>? allowedChildren;

  /// The raw `validate` flag: null when the annotation omits it (the reader
  /// reports what the annotation declares; *enabled* is the default the caller
  /// applies). A non-constant expression fails the build (see
  /// [AnnotationReader.readComponentAnnotation]).
  final bool? validate;
}

/// The `@A2uiGenProp` data read off a field. [minimum], [minItems], [format], and
/// [oneOf] are the verbatim passthrough options threaded onto [PropFieldEntry]
/// for `emitArgs`; [type] is the plain-scalar carrier that becomes
/// `PropFieldEntry.plainType`. Keeps the folded wire spellings (plain Strings
/// and the wire-form `{'$ref': target}` maps).
@internal
class PropAnnotation {
  const PropAnnotation({
    required this.description,
    required this.defaultValue,
    required this.required,
    this.minimum,
    this.minItems,
    this.format,
    this.oneOf,
    this.type,
    this.validate,
    this.bindable = false,
  });

  final String? description;
  final Object? defaultValue;
  final bool? required;
  final num? minimum;
  final int? minItems;
  final String? format;
  final List<Object?>? oneOf;
  final String? type;

  /// The raw field-level `validate` flag: null when the annotation omits it (the
  /// field inherits the component). A non-constant expression fails the build
  /// (see [AnnotationReader.readFieldAnnotations]).
  final bool? validate;

  /// Whether the field opts into whole-value DataBinding/FunctionCall for
  /// `nestedProps` / `arrayOfNestedProps`. Defaults to false; see
  /// `A2uiGenProp.bindable` for the a2ui_core 0.9.0 caution.
  final bool bindable;
}

/// Which field markers a constructor parameter (or its field) carries.
@internal
class FieldAnnotations {
  const FieldAnnotations({
    required this.prop,
    required this.writable,
    required this.child,
    required this.childList,
    required this.action,
  });

  final PropAnnotation? prop;
  final bool writable;
  final bool child;
  final bool childList;
  final bool action;
}

/// Reads the A2UI annotations off elements through the canonical-URI checkers
/// in `annotation_checkers.dart`. The [library] is the library of the class
/// currently being read; the caller sets it so the AST fallback can resolve
/// annotation stand-ins and recover enum elements beside it.
class AnnotationReader {
  /// Creates an annotation reader backed by [reader] for AST access.
  AnnotationReader(this._reader);

  /// Clears the package-wide [refClassResolver] the AST fold installs while a
  /// library is being read, so a stale resolver can never leak into another
  /// build step's fold.
  static void clearRefClassResolver() => refClassResolver = null;

  /// Parses annotated declarations for the AST fallback: the route taken when an
  /// annotation's constant cannot be computed.
  final ElementReader _reader;

  /// The library of the class currently being read; set by the facade so the
  /// AST fallback can resolve the annotation stand-ins beside it.
  set library(LibraryElement? value) {
    _library = value;
    // The AST route folds the `A2uiGenRef.<member>` named-constant spelling by
    // resolving the class beside the library under read (the parsed AST carries
    // no resolved elements), the same route `_enumClassOf` recovers enums.
    refClassResolver = value == null ? null : () => declaredClass('A2uiGenRef');
  }

  LibraryElement? get library => _library;

  LibraryElement? _library;

  /// The `@A2uiGenComponent` data on the annotated implementation class
  /// [componentClass].
  ComponentAnnotation readComponentAnnotation(InterfaceElement componentClass) {
    // The foreign / genuinely-unresolved gate: every marker this element carries
    // must be the one `package:a2uigen_annotation` declares.
    rejectForeignA2uiAnnotations(componentClass);
    final DartObject? value = annotationValue(
      componentClass,
      'A2uiGenComponent',
    );
    // The AST fold is consulted when the constant cannot be computed, but ONLY
    // once the canonical checker matched the annotation's type.
    final AnnotationArgs? args =
        hasAnnotationAst(componentClass, 'A2uiGenComponent')
        ? componentAnnotationArguments(componentClass)
        : null;
    if (value == null && args == null) {
      throw InvalidGenerationSourceError(
        'The class "${componentClass.name}" is not annotated with '
        '@A2uiGenComponent.',
        element: componentClass,
      );
    }
    if (value == null) {
      // The checker matched and the constant cannot be computed: every argument
      // is folded off the declaration AST.
      return ComponentAnnotation(
        name: args!.positional.isNotEmpty
            ? args.positional.first as String?
            : null,
        description: args.fields['description'] as String?,
        allowedParents: _stringListFromArgs(args, 'allowedParents'),
        allowedChildren: _stringListFromArgs(args, 'allowedChildren'),
        validate: validateFlag(
          constant: null,
          ast: () => args.fields['validate'] as bool?,
          declares: () =>
              _declaresNamed(componentClass, 'A2uiGenComponent', 'validate'),
          description:
              'The @A2uiGenComponent on "${componentClass.name}" declares',
          key: 'validate',
        ),
      );
    }
    return ComponentAnnotation(
      name: value.getField('name')?.toStringValue(),
      description: value.getField('description')?.toStringValue(),
      allowedParents: _stringList(value.getField('allowedParents')),
      allowedChildren: _stringList(value.getField('allowedChildren')),
      // The Dart-only codegen switch, folded like `requiresUserActivation` on
      // the function route. A non-constant expression fails the build naming the
      // argument.
      validate: validateFlag(
        constant: value.getField('validate')?.toBoolValue(),
        ast: () =>
            componentAnnotationArguments(componentClass)?.fields['validate']
                as bool?,
        declares: () =>
            _declaresNamed(componentClass, 'A2uiGenComponent', 'validate'),
        description:
            'The @A2uiGenComponent on "${componentClass.name}" declares',
        key: 'validate',
      ),
    );
  }

  /// The `@A2uiGenFunction` data on the annotated implementation class
  /// [functionClass]. The annotation constant is preferred; when it cannot be
  /// computed, the arguments are read from the declaration AST instead.
  /// `returnType` and `allowedCallers` are enum constants read by declared class
  /// name and member name (structural).
  FunctionAnnotation readFunctionAnnotation(InterfaceElement functionClass) {
    rejectForeignA2uiAnnotations(functionClass);
    final DartObject? value = annotationValue(functionClass, 'A2uiGenFunction');
    final AnnotationArgs? args = functionAnnotationArguments(functionClass);
    if (value == null && args == null) {
      throw InvalidGenerationSourceError(
        'The class "${functionClass.name}" is not annotated with '
        '@A2uiGenFunction.',
        element: functionClass,
      );
    }
    // The constant the enum fallbacks resolve their declared class against
    // (see [_annotationEnumClass]): set for the duration of this read so the AST
    // route can recover a member the analyzer null-folded under a same-named-enum
    // ambiguity.
    _functionConstant = value;
    try {
      if (value == null) {
        return FunctionAnnotation(
          name: args!.positional.isNotEmpty
              ? args.positional.first as String?
              : null,
          returnType: _returnTypeFromExpression(args.named('returnType')),
          description: args.fields['description'] as String?,
          allowedCallers: _allowedCallersFromExpression(
            args.named('allowedCallers'),
          ),
          requiresUserActivation:
              args.fields['requiresUserActivation'] as bool?,
        );
      }
      // The constant folds `returnType:` directly; when the same-named-enum
      // ambiguity null-folds it, the AST expression recovers the member by
      // declared class name. An absent argument reads as null.
      final A2uiReturnType? returnType =
          _returnTypeFromObject(value.getField('returnType')) ??
          _returnTypeFromExpression(args?.named('returnType'));
      return FunctionAnnotation(
        name: value.getField('name')?.toStringValue(),
        returnType: returnType,
        description:
            value.getField('description')?.toStringValue() ??
            args?.fields['description'] as String?,
        allowedCallers:
            _allowedCallersFromObject(value.getField('allowedCallers')) ??
            _allowedCallersFromExpression(args?.named('allowedCallers')),
        requiresUserActivation:
            value.getField('requiresUserActivation')?.toBoolValue() ??
            args?.fields['requiresUserActivation'] as bool?,
      );
    } finally {
      _functionConstant = null;
    }
  }

  /// The `@A2uiGenFunction` constant the enum fallbacks are currently reading,
  /// set by [readFunctionAnnotation] for the duration of one read.
  DartObject? _functionConstant;

  /// The field annotations on constructor parameter [parameter], read from the
  /// parameter itself and, when it induces one, the matching declared field
  /// (annotations may sit on either). The parameter's `enclosingElement` is the
  /// *constructor*, so the declared fields are looked up on the constructor's
  /// enclosing class.
  FieldAnnotations readFieldAnnotations(FormalParameterElement parameter) =>
      _readFieldAnnotationsImpl(parameter);

  FieldAnnotations _readFieldAnnotationsImpl(FormalParameterElement parameter) {
    final Element? owner = parameter.enclosingElement;
    final InterfaceElement? klass = owner is InterfaceElement
        ? owner
        : owner is ConstructorElement
        ? owner.enclosingElement
        : null;
    final FieldElement? field = klass?.fields
        .where((FieldElement f) => f.name == parameter.name)
        .firstOrNull;

    // Recognition is a canonical-URI checker call on the annotation's type
    // (`matchedA2uiMarkers`), never the written name. The annotation may sit on
    // either the parameter or the field it induces, so both are consulted.
    final Set<String> matched = <String>{
      for (final String marker in kA2uiMarkerNames)
        if (carriesA2uiMarker(parameter, marker) ||
            (field != null && carriesA2uiMarker(field, marker)))
          marker,
    };
    // A bare marker field carries no value anyone reads, so the declaration AST
    // is authoritative beside a checker match. On a real `package:` host the
    // constant DOES fold and the element route can still come back empty, so the
    // AST fold is consulted for every bare marker, matched or not.
    for (final String marker in kA2uiBareMarkers) {
      if (hasAnnotationAst(parameter, marker) ||
          (field != null && hasAnnotationAst(field, marker))) {
        matched.add(marker);
      }
    }

    DartObject? valueOf(String annotation) {
      final TypeChecker? checker = a2uiCheckerFor(annotation);
      if (checker == null) return null;
      for (final Element candidate in <Element>[parameter, ?field]) {
        for (final ElementAnnotation meta in candidate.metadata.annotations) {
          final InterfaceElement? marker = annotationClassOf(meta);
          if (marker == null || !checker.isExactly(marker)) continue;
          final DartObject? value = meta.computeConstantValue();
          if (value != null) return value;
        }
      }
      return null;
    }

    final DartObject? propValue = valueOf('A2uiGenProp');
    // Which route folds the passthrough values is decided by the *declared field
    // types* of the annotation class (structural recognition): a typed `oneOf`
    // rides the typed route; typed `format`/`type` fold through the enum folders.
    // The legacy `String`/`List<Object?>` spellings keep the verbatim passthrough.
    final bool typedOneOf = isTypedRefListField(propValue, 'oneOf');
    final bool typedFormat = isTypedEnumField(propValue, 'format');
    final bool typedType = isTypedEnumField(propValue, 'type');
    // The AST route for the `@A2uiGenProp` arguments: when the constant fold fails,
    // the passthrough args are read from the declaration AST, each folded through
    // [evaluateExpression]. The analyzer does not expose a `List<A2uiGenRef>`
    // constant as a DartObject list value at all, so the ref list folds on the
    // AST route whenever the declaration carries a `oneOf:` argument.
    AnnotationArgs? propArgs;
    bool propArgsRead = false;
    AnnotationArgs? propArgsFor() {
      if (propArgsRead) return propArgs;
      propArgsRead = true;
      // The AST route is consulted whenever the constant cannot be computed *or*
      // the declaration carries an argument the constant route cannot fold (a
      // `List<A2uiGenRef>`, or a malformed `A2uiGenRef.def('')`). A `validate:` the
      // constant route folds is *not* a reason to consult the AST: doing so would
      // route the whole `@A2uiGenProp` through the AST fold, where an unfoldable
      // argument could overwrite a value the constant route read correctly.
      final bool validateFolded =
          propValue?.getField('validate')?.toBoolValue() != null;
      final bool consultAst =
          propValue == null ||
          (typedOneOf &&
              (_declaresOneOf(parameter) ||
                  _declaresOneOf(field ?? parameter))) ||
          (!validateFolded &&
              (_declaresNamed(parameter, 'A2uiGenProp', 'validate') ||
                  (field != null &&
                      _declaresNamed(field, 'A2uiGenProp', 'validate'))));
      if (!consultAst) return propArgs = null;
      return propArgs =
          propAnnotationArguments(parameter, evenWhenConstantComputes: true) ??
          (field == null
              ? null
              : propAnnotationArguments(field, evenWhenConstantComputes: true));
    }

    // The Dart-only codegen switch, folded like `requiresUserActivation` on the
    // function route. A non-constant expression fails the build naming the field.
    final bool? validate = validateFlag(
      constant: propValue?.getField('validate')?.toBoolValue(),
      ast: () => propArgsFor()?.fields['validate'] as bool?,
      declares: () =>
          _declaresNamed(parameter, 'A2uiGenProp', 'validate') ||
          (field != null && _declaresNamed(field, 'A2uiGenProp', 'validate')),
      description:
          'The @A2uiGenProp on field "${parameter.name}" of @A2uiGenProps class '
          '"${klass?.name}" declares',
      key: 'validate',
    );

    final PropAnnotation? prop;
    if (propValue != null) {
      // `format`/`type` are enum constants and `oneOf` a `List<A2uiGenRef>`, folded
      // to their wire spellings on the AST route (see above). A malformed ref
      // fails the build naming the field: the constant route cannot see it, so
      // the AST consultation is authoritative.
      final AnnotationArgs? propArgs = propArgsFor();
      prop = PropAnnotation(
        description: propValue.getField('description')?.toStringValue(),
        defaultValue: dartObjectToPlain(propValue.getField('defaultValue')),
        required: propValue.getField('required')?.toBoolValue(),
        minimum: numberValue(propValue.getField('minimum')),
        minItems: propValue.getField('minItems')?.toIntValue(),
        format: typedFormat
            ? formatFromObject(propValue.getField('format'))
            : propValue.getField('format')?.toStringValue(),
        oneOf:
            propArgs?.refs('oneOf', parameter.name!) ??
            (typedOneOf ? null : plainList(propValue.getField('oneOf'))),
        // The plain-scalar carrier. A stand-in annotation class without the
        // `type` field yields a null getField — the carrier is simply absent.
        type: typedType
            ? scalarFromObject(propValue.getField('type'))
            : propValue.getField('type')?.toStringValue(),
        validate: validate,
        bindable: propValue.getField('bindable')?.toBoolValue() ?? false,
      );
    } else if (propArgsFor() case final AnnotationArgs propArgs) {
      prop = PropAnnotation(
        description: propArgs.fields['description'] as String?,
        defaultValue: propArgs.fields['defaultValue'],
        required: propArgs.fields['required'] as bool?,
        minimum: switch (propArgs.fields['minimum']) {
          final num value => value,
          _ => null,
        },
        minItems: switch (propArgs.fields['minItems']) {
          final int value => value,
          _ => null,
        },
        // The typed spellings on the AST fallback route: the enum members resolve
        // by name and the ref list folds each `A2uiGenRef.def(...)` creation — a
        // malformed ref fails the build naming the field here.
        format: typedFormat
            ? propArgs.format('format')
            : propArgs.fields['format'] as String?,
        oneOf:
            propArgs.refs('oneOf', parameter.name!) ??
            (typedOneOf
                ? null
                // The verbatim passthrough: only a *list* literal folds (the
                // constant route's `toListValue()` contract — a set literal
                // is not a list and stays absent).
                : switch (propArgs.fields['oneOf']) {
                    final List<Object?> value => value,
                    _ => null,
                  }),
        type: typedType
            ? propArgs.scalar('type')
            : propArgs.fields['type'] as String?,
        validate: validate,
        bindable: propArgs.fields['bindable'] as bool? ?? false,
      );
    } else {
      prop = null;
    }

    return FieldAnnotations(
      prop: prop,
      writable: matched.contains('A2uiGenWritable'),
      child: matched.contains('A2uiGenChild'),
      childList: matched.contains('A2uiGenChildList'),
      action: matched.contains('A2uiGenAction'),
    );
  }

  /// The computed constant of [element]'s annotation whose type the canonical
  /// checker for [annotation] accepts, or null when the element does not carry
  /// it (or its value cannot be computed).
  DartObject? annotationValue(Element element, String annotation) {
    final TypeChecker? checker = a2uiCheckerFor(annotation);
    if (checker == null) return null;
    for (final ElementAnnotation meta in element.metadata.annotations) {
      final InterfaceElement? marker = annotationClassOf(meta);
      if (marker == null || !checker.isExactly(marker)) continue;
      final DartObject? value = meta.computeConstantValue();
      if (value != null) return value;
    }
    return null;
  }

  /// The `@A2uiGenProp` arguments on [element] (a constructor parameter or its
  /// declared field) read from the declaration AST — the fallback route: when the
  /// constant fold fails the passthrough args are still readable off the
  /// annotation node, each folded through [evaluateExpression]. The fold is
  /// per-argument: an unfoldable argument contributes a null entry without
  /// discarding the foldable ones. A bare `@A2uiGenProp` with no arguments folds to
  /// *empty* args (not null). The annotation may sit on either the parameter or
  /// its declared field; the first node whose `@A2uiGenProp` carries at least one
  /// argument wins.
  AnnotationArgs? propAnnotationArguments(
    Element element, {
    bool evenWhenConstantComputes = false,
  }) {
    bool carries = false;
    for (final ElementAnnotation meta in element.metadata.annotations) {
      // The checker matched but the constant is unresolvable — the only
      // legitimate AST-fold trigger. A name match never opens this route.
      final InterfaceElement? marker = annotationClassOf(meta);
      if (marker == null || !a2uiPropChecker.isExactly(marker)) continue;
      if (meta.computeConstantValue() != null && !evenWhenConstantComputes) {
        continue; // Already readable.
      }
      carries = true;
    }
    if (!carries) return null;
    final AstNode? node = _reader.annotationNode(element);
    if (node is! FormalParameter) return null;
    final AnnotationArgs? args = annotationArguments(node, 'A2uiGenProp');
    if (args == null) return null;
    // The first node whose `@A2uiGenProp` carries at least one argument wins. On the
    // `evenWhenConstantComputes` route the node is consulted for arguments the
    // constant route cannot fold (the ref list, the `validate` literal), so a node
    // carrying any named argument qualifies.
    if (args.fields.isNotEmpty ||
        args.positional.isNotEmpty ||
        (evenWhenConstantComputes && args.named('oneOf') != null)) {
      return args;
    }
    return const AnnotationArgs(<String, Object?>{}, <Object?>[]);
  }

  /// Whether [element]'s parsed declaration carries an `@[annotation]` with a
  /// [key]: named argument. Used by the `validate` fold: a flag neither route can
  /// fold is only the *absent* flag when the declaration does not carry the
  /// argument at all — carrying it with a non-constant expression fails the build.
  bool _declaresNamed(Element element, String annotation, String key) {
    final AstNode? node = _reader.annotationNode(element);
    if (node == null) return false;
    final NodeList<Annotation>? metadata = switch (node) {
      final ClassDeclaration declaration => declaration.metadata,
      final EnumDeclaration declaration => declaration.metadata,
      final FunctionDeclaration declaration => declaration.metadata,
      final FormalParameter parameter => parameter.metadata,
      _ => null,
    };
    if (metadata == null) return false;
    for (final Annotation meta in metadata) {
      if (meta.name.name != annotation) continue;
      for (final Argument argument
          in meta.arguments?.arguments ?? const <Argument>[]) {
        if (argument case final NamedArgument named) {
          if (named.name.lexeme == key) return true;
        }
      }
    }
    return false;
  }

  /// Whether [element]'s parsed declaration carries an `@A2uiGenProp` with a
  /// `oneOf:` named argument. Used by [readFieldAnnotations]: the analyzer does
  /// not expose a `List<A2uiGenRef>` constant as a DartObject list value at all, so
  /// the AST route is consulted for the ref fold whenever the declaration carries
  /// the argument.
  bool _declaresOneOf(Element element) {
    final AstNode? node = _reader.annotationNode(element);
    if (node is! FormalParameter) return false;
    for (final Annotation meta in node.metadata) {
      if (meta.name.name != 'A2uiGenProp') continue;
      for (final Argument argument
          in meta.arguments?.arguments ?? const <Argument>[]) {
        if (argument case final NamedArgument named) {
          if (named.name.lexeme == 'oneOf') return true;
        }
      }
    }
    return false;
  }

  /// Whether [element] carries an `@[annotation]` whose canonical checker matched
  /// but whose constant cannot be computed — the synthetic-stand-in case: the
  /// annotation *element* resolves and is the one `package:a2uigen_annotation`
  /// declares, so the reader falls back to the declaration AST for the arguments.
  ///
  /// The trigger is "checker matched, constant unresolvable", keyed on the element
  /// model, never on `klass == null` alone: the element route ([annotationClassOf])
  /// sees a NON-`const` annotation; the value route ([annotationTypeClassOf]) sees
  /// an annotation whose element did not resolve while its computed value still
  /// carries the declared type; when NEITHER resolves, the written spelling decides
  /// — but only inside a stand-in library. A foreign same-named annotation is
  /// accepted by neither route and never opens the fold.
  ///
  /// The one case "already readable" does NOT cover is a **bare marker** — its
  /// constant folds, so the skip would hide it on a real `package:` host; for a
  /// bare marker the fold is consulted even when the constant folded.
  bool hasAnnotationAst(Element element, String annotation) {
    return _hasAnnotationAstImpl(element, annotation);
  }

  bool _hasAnnotationAstImpl(Element element, String annotation) {
    final bool bare = kA2uiBareMarkers.contains(annotation);
    final TypeChecker? checker = a2uiCheckerFor(annotation);
    if (checker == null) return false;
    // The library-scope URL check is the anchor for a bare marker whose
    // application reports no element and no typed value at all.
    final bool libraryScopeNamesMarker =
        bare && _canonicalLibraryScopeMarker(element, annotation);
    final List<ElementAnnotation> annotations = element.metadata.annotations;
    for (int i = 0; i < annotations.length; i++) {
      // The application this index refers to *on [element] itself*: for a
      // constructor parameter the element model's list is the enclosing
      // constructor's, so the plain index would ask about the wrong annotation
      // (see [_annotationAt]).
      final ElementAnnotation? meta = _annotationAt(element, i);
      if (meta == null) continue;
      if (!bare && meta.computeConstantValue() != null) {
        continue; // Already readable.
      }
      // The element route: the annotation resolves to the marker class's
      // constructor whether or not the constant folds. For a bare marker the value
      // route is asked beside it, and the class may also be named only by the trust
      // anchors below (the resolved declaration AST's constructor reference, or the
      // library's import/export resolution landing on the canonical class). The
      // anchors are canonical-URI checks; the written spelling never recognizes.
      final bool anchorsNameMarker =
          resolvedAnnotationClassOf(element, i) != null ||
          libraryScopeNamesMarker;
      final Element? resolved =
          annotationClassOf(meta) ??
          (bare ? annotationTypeClassOf(meta) : null) ??
          resolvedAnnotationClassOf(element, i);
      if (resolved != null && checker.isExactly(resolved) ||
          (bare && resolved == null && anchorsNameMarker)) {
        if (annotationArguments(_reader.declarationNode(element), annotation)
            case final AnnotationArgs _) {
          return true;
        }
        continue;
      }
      // The value route: the computed value's declared type names the class.
      final InterfaceElement? klass = annotationTypeClassOf(meta);
      if (klass != null) {
        if (!checker.isExactly(klass)) continue;
        if (annotationArguments(_reader.declarationNode(element), annotation)
            case final AnnotationArgs _) {
          return true;
        }
        continue;
      }
      // Neither route resolves the class. Two library-scope trust anchors still
      // name the canonical marker, and either opens the fold: the resolved
      // declaration AST's constructor reference, and the library's import/export
      // resolution of the written spelling landing on the canonical class. A
      // foreign same-named annotation passes neither, and the foreign gate fails.
      final bool anchor =
          resolvedAnnotationClassOf(element, i) != null ||
          _canonicalLibraryScopeMarker(element, annotation);
      if (!anchor) {
        // The written spelling alone counts only inside a stand-in library
        // (see [hasAnnotationNamed]).
        if (meta.element != null) continue;
        if (!_isStandInLibrary(element)) continue;
        if (_writtenName(element, meta) != annotation) continue;
      }
      if (annotationArguments(_reader.declarationNode(element), annotation)
          case final AnnotationArgs _) {
        return true;
      }
    }
    return false;
  }

  /// Whether [element] carries an `@[annotation]` the canonical checker for
  /// [annotation] accepts — the annotation's declaring URI decides, whether or not
  /// its constant can be computed. An annotation whose *class* the analyzer could
  /// not resolve at all but whose declaration AST spells the marker is still read;
  /// a foreign same-named annotation is NOT tolerated here. The tolerance is
  /// confined to a stand-in library where no URI can confirm the annotation package.
  bool hasAnnotationNamed(Element element, String annotation) {
    final TypeChecker? checker = a2uiCheckerFor(annotation);
    if (checker == null) return false;
    // The AST route, keyed on "the checker matched but the constant cannot be
    // computed": an annotation the canonical checker accepts whose
    // `computeConstantValue()` yields null is still the marker. Consulted FIRST
    // because the annotation type is recoverable there even when the annotation's
    // own `element` is not.
    if (hasAnnotationAst(element, annotation)) return true;
    final List<ElementAnnotation> annotations = element.metadata.annotations;
    for (int i = 0; i < annotations.length; i++) {
      final ElementAnnotation meta = annotations[i];
      // The element route: the annotation resolves to the marker class's
      // constructor whether or not the constant folds.
      final Element? resolved =
          annotationClassOf(meta) ?? resolvedAnnotationClassOf(element, i);
      if (resolved != null && checker.isExactly(resolved)) return true;
      // The value route: the computed value's declared type names the class.
      final InterfaceElement? marker = annotationTypeClassOf(meta);
      if (marker != null) {
        if (checker.isExactly(marker)) return true;
        continue;
      }
      // Unresolved annotation class: the resolved-AST constructor reference or the
      // library-scope canonical import anchor still names the marker (see
      // [hasAnnotationAst]); otherwise the written spelling counts only when the
      // element carries no same-named foreign annotation and is in a stand-in
      // library.
      if (resolvedAnnotationClassOf(element, i) != null ||
          _canonicalLibraryScopeMarker(element, annotation)) {
        return true;
      }
      if (hasForeignA2uiAnnotation(element)) continue;
      if (!_isStandInLibrary(element)) continue;
      final String? written = _writtenName(element, meta);
      if (written == annotation) return true;
    }
    return false;
  }

  /// Whether [element]'s own library is a stand-in: a source that is not a
  /// resolved `package:` (the analyzer's `synthetic:` scheme, or a test harness
  /// that lays the source out under a temp path).
  bool _isStandInLibrary(Element element) {
    final Uri? uri;
    try {
      uri = element.library?.uri;
    } on Object {
      return true;
    }
    if (uri == null) return true;
    final String rendered = uri.toString();
    return !rendered.startsWith('package:') && !rendered.startsWith('asset:');
  }

  /// Whether [element] carries an annotation whose class the element model
  /// resolves to a same-named A2UI marker declared OUTSIDE the canonical URI — the
  /// foreign case the build must fail for. Keyed on the element model only: the
  /// written AST name is never consulted, so an unresolved annotation class is not
  /// reported here, nor is a stand-in library.
  bool hasResolvableForeignA2uiAnnotation(Element element) {
    final List<ElementAnnotation> annotations = element.metadata.annotations;
    for (int i = 0; i < annotations.length; i++) {
      final ElementAnnotation meta = annotations[i];
      // All element-model routes decide: the annotation's class as the element
      // resolves it, the resolved declaration AST's constructor reference, and the
      // computed value's declared type. Either naming a marker class is enough to
      // ask the URI question.
      final InterfaceElement? marker =
          annotationClassOf(meta) ??
          resolvedAnnotationClassOf(element, i) ??
          annotationTypeClassOf(meta);
      if (marker == null) continue;
      final String? name = marker.name;
      if (name == null || !kA2uiReadMarkers.contains(name)) continue;
      if (a2uiCheckerFor(name)?.isExactly(marker) ?? false) continue;
      final String uri = marker.library.uri.toString();
      // Not a resolved `package:` at all: the stand-in case (see above).
      if (!uri.startsWith('package:')) continue;
      return true;
    }
    return false;
  }

  /// Fails the build when [element], which the pipeline is about to read, carries
  /// an annotation spelled with an A2UI marker name whose class the analyzer could
  /// not resolve at all (missing import, bad pubspec). Such an annotation can never
  /// satisfy a canonical-URI checker, so the build fails naming the import.
  void assertNoUnresolvedMarkerAnnotations(Element element) {
    if (hasResolvableForeignA2uiAnnotation(element)) return;
    for (final ElementAnnotation meta in element.metadata.annotations) {
      if (annotationClassOf(meta) != null) continue;
      final String? name = _writtenName(element, meta);
      if (name != null && kA2uiReadMarkers.contains(name)) {
        throw foreignA2uiAnnotationError(name, null, element);
      }
    }
  }

  /// Whether [element] carries any annotation spelled with one of the A2UI marker
  /// names — by the element model when the annotation class resolves, or by the
  /// written spelling on its parsed declaration when it does not. The gate the
  /// readers consult before failing the build for a foreign or unresolvable marker.
  /// The marker *spelling* is all this decides — name matching is legitimate here
  /// because it only asks whether an element is subject to the URI check at all.
  /// Nothing is ever recognized by name: every marker that reaches the pipeline is
  /// accepted by a canonical-URI checker.
  bool hasAnyA2uiAnnotation(Element element) {
    final List<ElementAnnotation> annotations = element.metadata.annotations;
    for (int i = 0; i < annotations.length; i++) {
      final ElementAnnotation meta = annotations[i];
      final InterfaceElement? marker = annotationClassOf(meta);
      if (marker != null && kA2uiReadMarkers.contains(marker.name)) {
        return true;
      }
      // The annotation class did not resolve (or resolved to something that is
      // not a class): the written spelling is all the element model has.
      final String? name = _writtenNameAt(element, i);
      if (name != null && kA2uiReadMarkers.contains(name)) return true;
    }
    // The annotation class resolved nowhere at all: the written spelling on the
    // parsed declaration is all the element model has (the tolerance for the app's
    // own annotation file).
    if (_spellsA2uiMarker(element)) return true;
    // The AST route: an annotation the canonical checker accepts whose constant
    // cannot be computed still spells a marker.
    for (final String marker in kA2uiReadMarkers) {
      if (hasAnnotationAst(element, marker)) return true;
    }
    return false;
  }

  /// Whether [element]'s library resolves the annotation class the written
  /// spelling [marker] names to the CANONICAL annotation source through the
  /// element model's import/export resolution. This is the URL check at LIBRARY
  /// scope, the trust anchor for the declaration-AST fold when the annotation's
  /// constant cannot be computed and the element model names no class for it. The
  /// resolution is the element model's, never a string match on the import
  /// directive. A host that imports a same-named annotation from a FOREIGN library
  /// resolves to the foreign class and the checker rejects it. The written spelling
  /// only selects WHICH argument text to fold once the library-scope URL check has
  /// passed.
  bool _canonicalLibraryScopeMarker(Element element, String marker) {
    final TypeChecker? checker = a2uiCheckerFor(marker);
    final LibraryElement? library = element.library;
    if (checker == null || library == null) return false;
    final Set<LibraryElement> seen = <LibraryElement>{library};
    final List<LibraryElement> queue = <LibraryElement>[library];
    while (queue.isNotEmpty) {
      final LibraryElement candidate = queue.removeAt(0);
      for (final LibraryFragment fragment in candidate.fragments) {
        for (final LibraryImport import in fragment.libraryImports) {
          final LibraryElement? imported = import.importedLibrary;
          if (imported == null) continue;
          final InterfaceElement? klass =
              imported.getClass(marker) ??
              imported.getEnum(marker) ??
              imported.getMixin(marker);
          if (klass != null && checker.isExactly(klass)) return true;
          if (seen.add(imported)) queue.add(imported);
        }
        for (final LibraryExport export in fragment.libraryExports) {
          final LibraryElement? exported = export.exportedLibrary;
          if (exported == null) continue;
          final InterfaceElement? klass =
              exported.getClass(marker) ??
              exported.getEnum(marker) ??
              exported.getMixin(marker);
          if (klass != null && checker.isExactly(klass)) return true;
          if (seen.add(exported)) queue.add(exported);
        }
      }
    }
    return false;
  }

  /// The resolved annotation AST of [annotation] in [element]'s **resolved**
  /// declaration, or null when the library is only parsed (or the node is
  /// unavailable). A `ResolvedLibraryResult` hands back the resolved tree, where
  /// `Annotation.element` is available even for a NON-`const` application whose
  /// constant never folded. For a [FormalParameterElement] the fragment node can be
  /// the enclosing `ConstructorDeclaration`, so its own metadata list is read off
  /// the constructor's parameter list by name.
  Annotation? _resolvedAnnotationAst(Element element, int index) {
    if (index < 0) return null;
    final LibraryElement? library = element.library;
    if (library == null) return null;
    try {
      final SomeParsedLibraryResult result = library.session
          .getParsedLibraryByElement(library);
      if (result is! ResolvedLibraryResult) return null;
      final FragmentDeclarationResult? declaration = result
          .getFragmentDeclaration(element.firstFragment);
      final NodeList<Annotation>? metadata = switch (declaration?.node) {
        final ClassDeclaration declaration => declaration.metadata,
        final EnumDeclaration declaration => declaration.metadata,
        final FunctionDeclaration declaration => declaration.metadata,
        final FormalParameter parameter
            when element is! FormalParameterElement ||
                parameter.name?.lexeme == element.name =>
          parameter.metadata,
        final ConstructorDeclaration declaration
            when element is FormalParameterElement &&
                declaration.parameters.parameters.any(
                  (FormalParameter p) => p.name?.lexeme == element.name,
                ) =>
          _parameterMetadata(declaration, element.name),
        _ => null,
      };
      if (metadata == null || index >= metadata.length) return null;
      return metadata[index];
    } on Object {
      return null;
    }
  }

  /// The metadata list of the constructor-declaration parameter named [name],
  /// or null when the declaration has no such parameter.
  NodeList<Annotation>? _parameterMetadata(
    ConstructorDeclaration declaration,
    String? name,
  ) {
    if (name == null) return null;
    for (final FormalParameter parameter in declaration.parameters.parameters) {
      if (parameter.name?.lexeme == name) return parameter.metadata;
    }
    return null;
  }

  /// The written name of [annotation] on [element], read from the parsed
  /// declaration AST through [ElementReader] (the element model has none for an
  /// unresolved annotation). Null when the declaration node is unavailable.
  String? _writtenName(Element element, ElementAnnotation annotation) =>
      _writtenNameAt(element, element.metadata.annotations.indexOf(annotation));

  /// The written name of the [index]th annotation on [element], read from the
  /// parsed declaration AST through [ElementReader]. Null when the declaration node
  /// or that annotation is unavailable. A constructor parameter's own fragment node
  /// is the enclosing `ConstructorDeclaration`, so for a [FormalParameterElement]
  /// the parameter's own metadata list is consulted instead. An annotation whose
  /// class the analyzer could not resolve reports no element at all, so the written
  /// spelling is the only thing there is to recognize — but it is a *spelling*,
  /// never a marker: only the canonical-URI checkers recognize.
  String? _writtenNameAt(Element element, int index) {
    if (index < 0) return null;
    final AstNode? node = _reader.declarationNode(element);
    final NodeList<Annotation>? metadata = switch (node) {
      final ClassDeclaration declaration => declaration.metadata,
      final EnumDeclaration declaration => declaration.metadata,
      final FunctionDeclaration declaration => declaration.metadata,
      final FormalParameter parameter
          when element is! FormalParameterElement ||
              parameter.name?.lexeme == element.name =>
        parameter.metadata,
      _ => null,
    };
    if (metadata == null || index >= metadata.length) return null;
    return metadata[index].name.name;
  }

  /// The [ElementAnnotation] of the [index]th annotation *on [element] itself*. For
  /// a [FormalParameterElement] the element model's `metadata.annotations` is the
  /// enclosing constructor's list, so the parameter's own parsed metadata decides
  /// the matching index (see [_writtenNameAt]). Null when the parameter's own list
  /// has nothing at that index.
  ElementAnnotation? _annotationAt(Element element, int index) {
    final List<ElementAnnotation> annotations = element.metadata.annotations;
    if (index < 0 || index >= annotations.length) return null;
    if (element is! FormalParameterElement) return annotations[index];
    final AstNode? node = _reader.declarationNode(element);
    if (node is! FormalParameter) return annotations[index];
    if (node.name?.lexeme != element.name) return annotations[index];
    final NodeList<Annotation> metadata = node.metadata;
    if (index >= metadata.length) return null;
    final String spelling = metadata[index].name.name;
    for (final ElementAnnotation meta in annotations) {
      if (_writtenName(element, meta) == spelling) return meta;
    }
    return null;
  }

  /// The resolved declaration AST's annotation for the [index]th annotation on
  /// [element], aligned with [_annotationAt] (see [_resolvedAnnotationAst]).
  Annotation? _resolvedAnnotationAt(Element element, int index) {
    if (index < 0) return null;
    final ElementAnnotation? meta = _annotationAt(element, index);
    if (meta != null) {
      final Annotation? ast = _resolvedAnnotationAst(
        element,
        element.metadata.annotations.indexOf(meta),
      );
      if (ast != null) return ast;
    }
    return _resolvedAnnotationAst(element, index);
  }

  /// The class the [index]th annotation on [element] resolves to in the
  /// **resolved** declaration AST — the annotation is `@Foo(...)`, so the resolved
  /// `Annotation.element` is `Foo`'s constructor and its enclosing element is the
  /// class. This is the third element-model route: the `ElementAnnotation.element`
  /// getter reads the *parsed* annotation node, which under a
  /// `ParsedLibraryResult` carries no resolved constructor reference, and
  /// `computeConstantValue()` is null for a NON-`const` application.
  InterfaceElement? resolvedAnnotationClassOf(Element element, int index) {
    return switch (_resolvedAnnotationAt(element, index)?.element) {
      final ConstructorElement constructor => constructor.enclosingElement,
      final InterfaceElement instance => instance,
      _ => null,
    };
  }

  /// Whether [element]'s parsed declaration carries an annotation spelled with one
  /// of the A2UI marker names, for the annotations whose class the analyzer could
  /// not resolve at all (`element` null). The tolerance for the app's own
  /// annotation file: until that file lands, `@A2uiGenProps()` and friends are
  /// unresolved spellings the pipeline still has to see. It is a *spelling* check,
  /// never a recognition check.
  bool _spellsA2uiMarker(Element element) {
    final List<ElementAnnotation> annotations = element.metadata.annotations;
    for (int i = 0; i < annotations.length; i++) {
      if (annotations[i].element != null) continue;
      final String? name = _writtenNameAt(element, i);
      if (name != null && kA2uiReadMarkers.contains(name)) return true;
    }
    return false;
  }

  /// The declared top-level class named [name] in the props class's library or any
  /// library it imports/exports; null when not found. Used by the classifier's
  /// `_enumClassOf` to recover an enum element when a type's element is not an
  /// [EnumElement] (an unresolved stand-in).
  InterfaceElement? declaredClass(String name) {
    final LibraryElement? library = this.library;
    if (library == null) return null;
    for (final LibraryElement visible in visibleLibraries(library)) {
      final InterfaceElement? klass =
          visible.getClass(name) ??
          visible.getEnum(name) ??
          visible.getMixin(name);
      if (klass != null) return klass;
    }
    return null;
  }

  /// The arguments of the `@[annotation]` on the parsed declaration [node], or null
  /// when the node does not carry it. Handles the declaration nodes the reader
  /// annotates: classes, top-level functions, and formal parameters. The AST is
  /// the *value* route, never the recognition route: the caller has already
  /// established the canonical checker matched.
  static AnnotationArgs? annotationArguments(AstNode? node, String annotation) {
    if (node == null) return null;
    final NodeList<Annotation>? metadata = switch (node) {
      final ClassDeclaration declaration => declaration.metadata,
      final FunctionDeclaration declaration => declaration.metadata,
      final FormalParameter parameter => parameter.metadata,
      _ => null,
    };
    if (metadata == null) return null;
    for (final Annotation meta in metadata) {
      if (meta.name.name != annotation) continue;
      return readAnnotationArguments(meta);
    }
    return null;
  }

  /// The arguments of the `@A2uiGenFunction` on the parsed class declaration
  /// [node], or null when the node does not carry it.
  static AnnotationArgs? classAnnotationArguments(
    AstNode? node,
    String annotation,
  ) {
    if (node is! ClassDeclaration) return null;
    for (final Annotation meta in node.metadata) {
      if (meta.name.name != annotation) continue;
      return readAnnotationArguments(meta);
    }
    return null;
  }

  static AnnotationArgs? readAnnotationArguments(Annotation meta) {
    final ArgumentList? argumentList = meta.arguments;
    if (argumentList == null) {
      // A bare `@A2uiGenChild` marker: no arguments at all.
      return const AnnotationArgs(<String, Object?>{}, <Object?>[]);
    }
    final Map<String, Object?> fields = <String, Object?>{};
    final Map<String, Expression> expressions = <String, Expression>{};
    final List<Object?> positional = <Object?>[];
    for (final Argument argument in argumentList.arguments) {
      if (argument case final NamedArgument named) {
        final String name = named.name.lexeme;
        expressions[name] = named.argumentExpression;
        fields[name] = evaluateExpression(named.argumentExpression);
      } else {
        positional.add(evaluateExpression(argument.argumentExpression));
      }
    }
    return AnnotationArgs(fields, positional, expressions: expressions);
  }

  /// [library] and every library reachable from it through imports and
  /// exports, breadth-first, each visited once.
  static Iterable<LibraryElement> visibleLibraries(LibraryElement library) {
    final Set<LibraryElement> seen = <LibraryElement>{library};
    final List<LibraryElement> queue = <LibraryElement>[library];
    final List<LibraryElement> result = <LibraryElement>[];
    while (queue.isNotEmpty) {
      final LibraryElement current = queue.removeAt(0);
      result.add(current);
      for (final LibraryImport import in current.firstFragment.libraryImports) {
        if (import.importedLibrary case final LibraryElement imported) {
          if (seen.add(imported)) queue.add(imported);
        }
      }
      for (final LibraryExport export in current.firstFragment.libraryExports) {
        if (export.exportedLibrary case final LibraryElement exported) {
          if (seen.add(exported)) queue.add(exported);
        }
      }
    }
    return result;
  }

  /// The `@A2uiGenFunction` arguments read from [body]'s declaration AST, or null when
  /// the declaration does not carry the annotation. [annotationArguments] folds
  /// literals but not enum constants, so this route re-reads the same node and
  /// keeps the *expressions* of the named arguments for the enum fields to resolve
  /// by name.
  AnnotationArgs? functionAnnotationArguments(InterfaceElement annotatedClass) {
    return AnnotationReader.classAnnotationArguments(
      _reader.declarationNode(annotatedClass),
      'A2uiGenFunction',
    );
  }

  /// The arguments of the `@A2uiGenComponent` on the annotated implementation class
  /// [componentClass]'s declaration AST, or null when the declaration does not
  /// carry the annotation (the AST fallback [readComponentAnnotation]'s `validate`
  /// fold consults).
  AnnotationArgs? componentAnnotationArguments(
    InterfaceElement componentClass,
  ) {
    return AnnotationReader.classAnnotationArguments(
      _reader.declarationNode(componentClass),
      'A2uiGenComponent',
    );
  }

  /// The [object] as an [A2uiReturnType], recognized structurally: the value's
  /// declared type must be named `A2uiReturnType` and its member name must name one
  /// of the published members. Null when the annotation omits the argument — the
  /// reader then infers the return type from the body's Dart signature.
  A2uiReturnType? _returnTypeFromObject(DartObject? object) {
    if (object == null || object.isNull) return null;
    final String? member = enumMemberName(object);
    if (!_typeIsNamed(object.type, 'A2uiReturnType')) return null;
    return A2uiReturnType.values
        .where((A2uiReturnType value) => value.name == member)
        .firstOrNull;
  }

  /// The [expression] as an [A2uiReturnType] on the AST fallback route: the
  /// `Foo.bar` spelling, recognized by declared class name and member name. When
  /// the parsed expression carries no resolved element — a second `A2uiReturnType`
  /// makes the identifier ambiguous — the member is recovered by declared class
  /// name through [declaredClass].
  A2uiReturnType? _returnTypeFromExpression(Expression? expression) {
    final String? member =
        enumMemberFromExpression(expression, 'A2uiReturnType') ??
        _declaredEnumMember(expression, 'A2uiReturnType');
    if (member == null) return null;
    return A2uiReturnType.values
        .where((A2uiReturnType value) => value.name == member)
        .firstOrNull;
  }

  /// The [object] as an [AllowedCallers], recognized structurally the way
  /// [_returnTypeFromObject] recognizes the return type. Null when the annotation
  /// omits the argument (callers omit-by-default).
  AllowedCallers? _allowedCallersFromObject(DartObject? object) {
    if (object == null || object.isNull) return null;
    final String? member = enumMemberName(object);
    if (!_typeIsNamed(object.type, 'AllowedCallers')) return null;
    return AllowedCallers.values
        .where((AllowedCallers value) => value.name == member)
        .firstOrNull;
  }

  /// The [expression] as an [AllowedCallers] on the AST fallback route: the
  /// `Foo.bar` spelling, recognized by declared class name and member name,
  /// with the same ambiguous-import recovery [_returnTypeFromExpression] uses.
  AllowedCallers? _allowedCallersFromExpression(Expression? expression) {
    final String? member =
        enumMemberFromExpression(expression, 'AllowedCallers') ??
        _declaredEnumMember(expression, 'AllowedCallers');
    if (member == null) return null;
    return AllowedCallers.values
        .where((AllowedCallers value) => value.name == member)
        .firstOrNull;
  }

  /// The `bar` of `Foo.bar` on the AST route when the parsed expression carries no
  /// resolved element: a same-named enum imported into the host library makes the
  /// identifier ambiguous. The receiver must spell [enumName] and the member must
  /// exist on the class [declaredClass] resolves by that name.
  String? _declaredEnumMember(Expression? expression, String enumName) {
    if (expression == null) return null;
    final (String? receiver, String? member) = switch (expression) {
      final PrefixedIdentifier id => (id.prefix.name, id.identifier.name),
      final PropertyAccess access when access.target is SimpleIdentifier => (
        (access.target as SimpleIdentifier).name,
        access.propertyName.name,
      ),
      _ => (null, null),
    };
    if (receiver != enumName || member == null) return null;
    // The class the *annotation constant* is spelled for: prefer the one the
    // constant's own type names, fall back to [declaredClass].
    final InterfaceElement? klass =
        _annotationEnumClass(enumName) ?? declaredClass(enumName);
    if (klass == null) return null;
    return klass.fields
        .where(
          (FieldElement field) => field.isEnumConstant && field.name == member,
        )
        .firstOrNull
        ?.name;
  }

  /// The enum class the `@A2uiGenFunction` constant currently being read is spelled
  /// for: the declared type named [enumName] of its `returnType` /
  /// `allowedCallers` field, or null when no constant is being read or its type
  /// view is unavailable.
  InterfaceElement? _annotationEnumClass(String enumName) {
    final DartObject? value = _functionConstant;
    if (value == null) return null;
    for (final String key in <String>['returnType', 'allowedCallers']) {
      final DartType? type = value.getField(key)?.type;
      if (type case final InterfaceType interface
          when interface.element.name == enumName) {
        return interface.element;
      }
    }
    return null;
  }

  /// Whether [type] is the declared interface type named [name].
  bool _typeIsNamed(DartType? type, String name) => switch (type) {
    final InterfaceType interface when interface.element.name == name => true,
    _ => false,
  };

  List<String>? _stringList(DartObject? object) {
    final List<DartObject>? list = object?.toListValue();
    if (list == null) return null;
    return <String>[
      for (final DartObject e in list)
        if (e.toStringValue() case final String s) s,
    ];
  }

  /// The named argument [key]'s `List<String>` literal on the AST fallback
  /// route (the `allowedParents`/`allowedChildren` of `@A2uiGenComponent`), or
  /// null when the argument is absent or not a list of strings.
  List<String>? _stringListFromArgs(AnnotationArgs args, String key) {
    return switch (args.fields[key]) {
      final List<Object?> list => <String>[
        for (final Object? item in list)
          if (item is String) item,
      ],
      _ => null,
    };
  }
}
