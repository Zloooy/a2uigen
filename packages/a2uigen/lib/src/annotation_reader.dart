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

import 'dart:io' show Directory, File;

import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/analysis/utilities.dart' show parseString;
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/constant/value.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:collection/collection.dart';
import 'package:meta/meta.dart' show internal;
import 'package:source_gen/source_gen.dart';

import 'package:a2uigen_annotation/annotations.dart'
    show ActionContract, CallContract, FunctionSpec, A2uiFunctionReturn;

import 'annotation_checkers.dart';
import 'const_eval.dart';
import 'element_reader.dart';
import 'props_model.dart'
    show
        A2uiReturnType,
        AllowedCallers,
        CodecRef,
        CodecRefKind,
        FunctionModel,
        ReturnAnnotation;
import 'props_reader.dart';
import 'schema_assembler.dart';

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

  /// The named argument [name]'s `RemovedScalar` spelling on the AST fallback route
  /// — the `bar` of `RemovedScalar.bar`, recognized structurally — folded to the
  /// plain JSON type string it carries, or null when absent or foreign.
  String? scalar(String name) {
    final String? member = scalarMemberFromExpression(named(name));
    return ScalarCarrier.values
        .where((ScalarCarrier value) => value.name == member)
        .map((ScalarCarrier value) => value.wire)
        .firstOrNull;
  }

  /// The named argument [name]'s `RemovedFormat` spelling on the AST fallback route
  /// — the `bar` of `RemovedFormat.bar`, recognized structurally — folded to the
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
  /// absent. `PropsReader` treats a null as "infer it from the body's Dart signature".
  final ReturnAnnotation? returnType;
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
    this.allowAnyChild = false,
    this.validate,
  });

  final String? name;
  final String? description;
  final List<String>? allowedParents;
  final List<String>? allowedChildren;

  /// Whether the component accepts any child type. Defaults to false.
  final bool allowAnyChild;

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
    required this.required,
    this.oneOf,
    this.minItems,
    this.validate,
    this.bindable = false,
    this.calls,
    this.contract,
    this.codec,
  });

  final bool? required;
  final List<Object?>? oneOf;

  /// Carrier-sourced minItems (e.g. A2uiChildList.minItems). D20 removed
  /// minItems from A2uiGenProp but the child-list carrier still carries it.
  final int? minItems;

  /// The raw field-level `validate` flag: null when the annotation omits it (the
  /// field inherits the component). A non-constant expression fails the build
  /// (see [AnnotationReader.readFieldAnnotations]).
  final bool? validate;

  /// Whether the field opts into whole-value DataBinding/FunctionCall for
  /// `nestedProps` / `arrayOfNestedProps`. Defaults to false; see
  /// `A2uiGenProp.bindable` for the a2ui_core 0.9.0 caution.
  final bool bindable;

  /// The whitelisted [FunctionSpec]s, or null when absent.
  final List<FunctionSpec>? calls;

  /// The value-form axis, or null when absent.
  final CallContract? contract;

  /// The codec for this property (D9 level 4), or null when absent.
  final CodecRef? codec;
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
    this.actionContract,
  });

  final PropAnnotation? prop;
  final bool writable;
  final bool child;
  final bool childList;
  final bool action;
  final ActionContract? actionContract;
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
        allowAnyChild: args.fields['allowAnyChild'] as bool? ?? false,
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
      description:
          value.getField('description')?.toStringValue() ??
          componentAnnotationArguments(componentClass)?.fields['description']
              as String?,
      allowedParents: _stringList(value.getField('allowedParents')),
      allowedChildren: _stringList(value.getField('allowedChildren')),
      allowAnyChild: value.getField('allowAnyChild')?.toBoolValue() ?? false,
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
      final String className = functionClass.name ?? '';
      if (value == null) {
        return FunctionAnnotation(
          name: args!.positional.isNotEmpty
              ? args.positional.first as String?
              : null,
          returnType: _returnTypeFromExpression(
            args.named('returnType'),
            element: functionClass,
            className: className,
          ),
          description: args.fields['description'] as String?,
          allowedCallers: _allowedCallersFromExpression(
            args.named('allowedCallers'),
          ),
          requiresUserActivation:
              args.fields['requiresUserActivation'] as bool?,
        );
      }
      final Expression? returnExpr = args?.named('returnType');
      final ReturnAnnotation? returnType =
          _returnTypeFromObject(
            value.getField('returnType'),
            expression: returnExpr,
            element: functionClass,
            className: className,
          ) ??
          _returnTypeFromExpression(
            returnExpr,
            element: functionClass,
            className: className,
          );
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
        : owner is MethodElement
        ? (owner.enclosingElement is InterfaceElement
              ? owner.enclosingElement as InterfaceElement
              : null)
        : null;
    final FieldElement? field = klass?.fields
        .where((FieldElement f) => f.name == parameter.name)
        .firstOrNull;

    _rejectRemovedMarkers(parameter, field, klass);

    // Recognition is a canonical-URI checker call on the annotation's type
    // (`matchedA2uiMarkers`), never the written name. The annotation may sit on
    // either the parameter or the field it induces, so both are consulted.
    final Set<String> matched = <String>{
      for (final A2uiMarker marker in A2uiMarker.values)
        if (carriesA2uiMarker(parameter, marker) ||
            (field != null && carriesA2uiMarker(field, marker)))
          marker.markerName,
    };
    // A bare marker field carries no value anyone reads, so the declaration AST
    // is authoritative beside a checker match. On a real `package:` host the
    // constant DOES fold and the element route can still come back empty, so the
    // AST fold is consulted for every bare marker, matched or not.
    for (final A2uiMarker marker in kA2uiBareMarkers) {
      if (hasAnnotationAst(parameter, marker.markerName) ||
          (field != null && hasAnnotationAst(field, marker.markerName))) {
        matched.add(marker.markerName);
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

    AnnotationArgs? propArgs;
    bool propArgsRead = false;
    AnnotationArgs? propArgsFor() {
      if (propArgsRead) return propArgs;
      propArgsRead = true;
      final bool validateFolded =
          propValue?.getField('validate')?.toBoolValue() != null;
      bool declares(String name) =>
          _declaresNamed(parameter, 'A2uiGenProp', name) ||
          (field != null && _declaresNamed(field, 'A2uiGenProp', name));
      final bool consultAst =
          propValue == null ||
          (!validateFolded && declares('validate')) ||
          declares('calls') ||
          declares('contract') ||
          declares('oneOf') ||
          declares('bindable') ||
          declares('action') ||
          declares('call') ||
          declares('writable') ||
          declares('child') ||
          declares('children') ||
          declares('variants') ||
          declares('actionContract') ||
          declares('callContract') ||
          declares('minItems') ||
          declares('codec');
      if (!consultAst) return propArgs = null;
      return propArgs =
          propAnnotationArguments(parameter, evenWhenConstantComputes: true) ??
          (field == null
              ? null
              : propAnnotationArguments(field, evenWhenConstantComputes: true));
    }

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

    PropAnnotation? prop;
    bool action = false;
    bool writable = false;
    bool child = false;
    bool childList = false;
    ActionContract? actionContract;
    List<Object?>? carrierOneOf;

    if (propValue != null || propArgsFor() != null) {
      final AnnotationArgs? args = propArgsFor();
      final String fieldName = parameter.name ?? '<unknown>';
      final String className = klass?.name ?? '<unknown>';

      // Hard-switch rejections.
      if (_declaresNamed(parameter, 'A2uiGenProp', 'bindable') ||
          (field != null && _declaresNamed(field, 'A2uiGenProp', 'bindable')) ||
          (args != null &&
              (args.fields.containsKey('bindable') ||
                  args.named('bindable') != null))) {
        throw InvalidGenerationSourceError(
          'Field "$fieldName" of @A2uiGenProps class "$className" declares '
          'bindable: bindable is not supported by a2ui_core 0.10.0.',
          element: klass ?? parameter,
        );
      }

      if (_declaredOrConstPresent(propValue, args, parameter, field, 'oneOf')) {
        throw InvalidGenerationSourceError(
          'Field "$fieldName" of @A2uiGenProps class "$className" declares '
          'oneOf: oneOf belongs inside the action/call carrier '
          '(action: A2uiAction(oneOf: ...) or call: A2uiCall(oneOf: ...)).',
          element: klass ?? parameter,
        );
      }
      // Legacy flat `calls` key is no longer supported; use .call variants.
      final bool callsPresent = _declaredOrConstPresent(
        propValue,
        args,
        parameter,
        field,
        'calls',
      );
      if (callsPresent) {
        throw InvalidGenerationSourceError(
          'Field "$fieldName" of @A2uiGenProps class "$className" declares '
          'calls on @A2uiGenProp: move it to call: A2uiCall(calls: ..., contract: ...).',
          element: klass ?? parameter,
        );
      }

      // Role is determined by the A2uiGenProp named constructor
      // (action/call/child/children) or by direct fields on A2uiGenProp.
      final String? ctorName = _propConstructorName(parameter, field);
      final bool hasAction = ctorName == 'action';
      final bool hasCall = ctorName == 'call';
      final bool hasChild = ctorName == 'child';
      final bool hasChildren = ctorName == 'children';
      // Writable is type-driven (A2uiWritable<T>), not an annotation carrier.
      final List<String> carriers = <String>[
        if (hasAction) 'action',
        if (hasCall) 'call',
        if (hasChild) 'child',
        if (hasChildren) 'children',
      ];
      if (carriers.length > 1) {
        throw InvalidGenerationSourceError(
          'Field "$fieldName" of @A2uiGenProps class "$className" declares '
          'more than one A2uiGenProp carrier (${carriers.join(', ')}): at most '
          'one of action/call/writable/child/children is allowed.',
          element: klass ?? parameter,
        );
      }

      action = hasAction;
      writable = false; // Writable is type-driven (A2uiWritable<T>).
      child = hasChild;
      childList = hasChildren;

      List<FunctionSpec>? calls;
      CallContract? contract;
      int? childListMinItems;

      if (hasAction) {
        actionContract =
            actionContractFromObject(propValue?.getField('actionContract')) ??
            actionContractFromObject(propValue?.getField('contract')) ??
            _actionContractFromArgs(args);
      }
      if (hasCall) {
        // New shape has no calls whitelist on A2uiGenProp.call(); keep null.
        calls = null;
        contract =
            callContractFromObject(
              propValue?.getField('callContract'),
              fieldName: fieldName,
            ) ??
            callContractFromObject(
              propValue?.getField('contract'),
              fieldName: fieldName,
            ) ??
            (args == null
                ? null
                : _callContractFromExpression(
                    args.named('contract'),
                    fieldName: fieldName,
                  ));
      }
      if (hasChildren) {
        childListMinItems = propValue?.getField('minItems')?.toIntValue();
        final Object? astMin = args?.fields['minItems'];
        if (childListMinItems == null && astMin is int) {
          childListMinItems = astMin;
        }
      }

      // Variants (A2uiSchema list) for action/call roles.
      final List<Object?>? variants = _readVariants(
        propValue: propValue,
        args: args,
        fieldName: fieldName,
        isAction: hasAction,
        isCall: hasCall,
        element: klass ?? parameter,
      );
      if (variants != null) {
        if (variants.isEmpty) {
          throw InvalidGenerationSourceError(
            'Field "$fieldName" of @A2uiGenProps class "$className" declares '
            'an empty variants list: provide at least one A2uiSchema alternative '
            'or omit variants.',
            element: klass ?? parameter,
          );
        }
        carrierOneOf = variants;
        if (hasCall) {
          final List<FunctionSpec> extracted =
              _extractFunctionSpecsFromVariants(
                propValue: propValue,
                args: args,
                fieldName: fieldName,
                element: klass ?? parameter,
              );
          if (extracted.isNotEmpty) {
            calls = extracted;
          }
        }
      }

      final int? flatMinItems =
          propValue?.getField('minItems')?.toIntValue() ??
          (args?.fields['minItems'] is int
              ? args?.fields['minItems'] as int
              : null);
      int? effectiveMinItems = hasChildren
          ? (childListMinItems ?? flatMinItems)
          : flatMinItems;

      final CodecRef? codec = _readCodecArg(
        constant: propValue?.getField('codec'),
        expression: args?.named('codec'),
        className: className,
        fieldName: fieldName,
        element: klass ?? parameter,
      );

      prop = PropAnnotation(
        required:
            propValue?.getField('required')?.toBoolValue() ??
            args?.fields['required'] as bool?,
        oneOf: carrierOneOf,
        minItems: effectiveMinItems,
        validate: validate,
        bindable: false,
        calls: calls,
        contract: contract,
        codec: codec,
      );
    }

    return FieldAnnotations(
      prop: prop,
      writable: writable,
      child: child,
      childList: childList,
      action: action,
      actionContract: actionContract,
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
      final String annName = meta.name.name;
      if (annName != annotation && !annName.startsWith('$annotation.')) {
        continue;
      }
      for (final Argument argument
          in meta.arguments?.arguments ?? const <Argument>[]) {
        if (argument case final NamedArgument named) {
          if (named.name.lexeme == key) return true;
        }
      }
    }
    return false;
  }

  /// Rejects old role marker annotations (carrier hard switch) with migration
  /// guidance. Detects by written name so it works even when the marker class is
  /// gone/unresolved.
  void _rejectRemovedMarkers(
    FormalParameterElement parameter,
    FieldElement? field,
    InterfaceElement? klass,
  ) {
    for (final Element candidate in <Element>[parameter, ?field]) {
      final String? marker = _findRemovedMarkerName(candidate);
      if (marker == null) continue;
      final String fieldName = parameter.name ?? '<unknown>';
      final String className = klass?.name ?? '<unknown>';
      final String replacement = _removedMarkerReplacement(marker, candidate);
      throw InvalidGenerationSourceError(
        'Field "$fieldName" of @A2uiGenProps class "$className" uses the '
        'removed marker @$marker. Use $replacement instead.',
        element: klass ?? parameter,
      );
    }
  }

  String? _findRemovedMarkerName(Element element) {
    // Resolved/tombstone case: checker matches.
    for (final String marker in kRemovedMarkerNames) {
      final TypeChecker? checker = removedMarkerCheckerFor(marker);
      if (checker == null) continue;
      for (final ElementAnnotation meta in element.metadata.annotations) {
        final InterfaceElement? klass = annotationClassOf(meta);
        if (klass != null && checker.isExactly(klass)) return marker;
      }
      // AST/written-name case (including unresolved/gone marker).
      if (_hasRemovedMarkerAst(element, marker)) return marker;
    }
    return null;
  }

  bool _hasRemovedMarkerAst(Element element, String marker) {
    final AstNode? node = _reader.declarationNode(element);
    final NodeList<Annotation>? metadata = switch (node) {
      final FormalParameter parameter => parameter.metadata,
      final ClassDeclaration declaration => declaration.metadata,
      final EnumDeclaration declaration => declaration.metadata,
      final FunctionDeclaration declaration => declaration.metadata,
      _ => null,
    };
    if (metadata == null) return false;
    for (final Annotation meta in metadata) {
      if (meta.name.name == marker) return true;
    }
    return false;
  }

  String _removedMarkerReplacement(String marker, Element element) {
    switch (marker) {
      case 'A2uiGenWritable':
        return 'writable: A2uiWritable()';
      case 'A2uiGenChild':
        return 'child: A2uiChild()';
      case 'A2uiGenChildList':
        return 'children: A2uiChildList(...)';
      case 'A2uiGenAction':
        final ActionContract? contract = _removedActionContract(element);
        if (contract != null) {
          final String contractName = _actionContractName(contract);
          return 'action: A2uiAction(contract: $contractName)';
        }
        return 'action: A2uiAction(...)';
      default:
        return 'the corresponding @A2uiGenProp carrier';
    }
  }

  ActionContract? _removedActionContract(Element element) {
    // Try constant value.
    for (final ElementAnnotation meta in element.metadata.annotations) {
      final InterfaceElement? klass = annotationClassOf(meta);
      final TypeChecker? checker = removedMarkerCheckerFor('A2uiGenAction');
      if (klass == null || checker == null || !checker.isExactly(klass)) {
        continue;
      }
      final DartObject? value = meta.computeConstantValue();
      final ActionContract? contract = actionContractFromObject(
        value?.getField('contract'),
      );
      if (contract != null) return contract;
    }
    // AST fallback: look for contract: ActionContract.<member>
    final AstNode? node = _reader.declarationNode(element);
    final NodeList<Annotation>? metadata = switch (node) {
      final FormalParameter parameter => parameter.metadata,
      _ => null,
    };
    if (metadata == null) return null;
    for (final Annotation meta in metadata) {
      if (meta.name.name != 'A2uiGenAction') continue;
      for (final Argument arg
          in meta.arguments?.arguments ?? const <Argument>[]) {
        if (arg is! NamedArgument || arg.name.lexeme != 'contract') continue;
        final String? member = _actionContractMemberFromExpression(
          arg.argumentExpression,
        );
        return _actionContractFromName(member);
      }
    }
    return null;
  }

  String? _actionContractMemberFromExpression(Expression? expression) {
    // ActionContract.any / ActionContract.eventOnly
    if (expression is PrefixedIdentifier) {
      if (expression.prefix.name == 'ActionContract') {
        return expression.identifier.name;
      }
    }
    if (expression is PropertyAccess) {
      final Expression? target = expression.target;
      if (target is SimpleIdentifier && target.name == 'ActionContract') {
        return expression.propertyName.name;
      }
    }
    // Try resolved element.
    final Element? element = switch (expression) {
      final PrefixedIdentifier id => id.identifier.element,
      final PropertyAccess access => access.propertyName.element,
      _ => null,
    };
    if (element case final FieldElement field) {
      if (field.isStatic && field.enclosingElement.name == 'ActionContract') {
        return field.name;
      }
    }
    return null;
  }

  ActionContract? _actionContractFromName(String? name) => switch (name) {
    'any' => ActionContract.any,
    'eventOnly' => ActionContract.eventOnly,
    _ => null,
  };

  String _actionContractName(ActionContract contract) {
    if (identical(contract, ActionContract.any) ||
        (contract.allowEvent && contract.allowFunctionCall)) {
      return 'ActionContract.any';
    }
    if (identical(contract, ActionContract.eventOnly) ||
        (contract.allowEvent && !contract.allowFunctionCall)) {
      return 'ActionContract.eventOnly';
    }
    return 'ActionContract(...)';
  }

  bool _declaredOrConstPresent(
    DartObject? propValue,
    AnnotationArgs? args,
    FormalParameterElement parameter,
    FieldElement? field,
    String name,
  ) {
    final DartObject? v = propValue?.getField(name);
    if (v != null && !v.isNull) return true;
    if (args != null &&
        (args.fields.containsKey(name) || args.named(name) != null)) {
      // A key present in AST args means it was declared.
      final Object? av = args.fields[name];
      if (av != null) return true;
      if (args.named(name) != null) return true;
      // could be explicit null literal - still declared
    }
    return _declaresNamed(parameter, 'A2uiGenProp', name) ||
        (field != null && _declaresNamed(field, 'A2uiGenProp', name));
  }

  String? _propConstructorName(
    FormalParameterElement parameter,
    FieldElement? field,
  ) {
    for (final Element candidate in <Element>[parameter, ?field]) {
      // AST route first (works when declaration node is available).
      final AstNode? node = _reader.declarationNode(candidate);
      final NodeList<Annotation>? metadata = switch (node) {
        final FormalParameter p => p.metadata,
        final VariableDeclaration v =>
          (v.parent is VariableDeclarationList)
              ? ((v.parent!.parent) is FieldDeclaration
                    ? ((v.parent!.parent) as FieldDeclaration).metadata
                    : null)
              : null,
        _ => null,
      };
      if (metadata != null) {
        for (final Annotation meta in metadata) {
          final String annName = meta.name.name;
          if (annName != 'A2uiGenProp' && !annName.startsWith('A2uiGenProp.')) {
            continue;
          }
          final String? ctor = meta.constructorName?.name;
          if (ctor != null && ctor.isNotEmpty) return ctor;
          // If name is qualified (A2uiGenProp.action) but constructorName node was not exposed as expected,
          // recover from the qualified name.
          if (annName.startsWith('A2uiGenProp.')) {
            final String recovered = annName.substring('A2uiGenProp.'.length);
            if (recovered.isNotEmpty) return recovered;
          }
          // unnamed constructor
          return null;
        }
      }

      // Element-model fallback: resolved constructor element name.
      for (final ElementAnnotation meta in candidate.metadata.annotations) {
        final Element? annElement = meta.element;
        if (annElement is ConstructorElement) {
          final InterfaceElement enclosing = annElement.enclosingElement;
          if (enclosing.name == 'A2uiGenProp') {
            final String name = annElement.name ?? '';
            // Analyzer versions expose unnamed constructor as '' or 'new'.
            if (name.isEmpty || name == 'new') return null;
            return name;
          }
        }
        final DartObject? value = meta.computeConstantValue();
        final DartType? type = value?.type;
        if (type is InterfaceType && type.element.name == 'A2uiGenProp') {
          // Try constructorInvocation if available (newer analyzer).
          try {
            final dynamic dyn = value as dynamic;
            // ignore: avoid_dynamic_calls
            final dynamic invocation = dyn.constructorInvocation;
            // ignore: avoid_dynamic_calls
            final dynamic ctor = invocation?.constructor;
            // ignore: avoid_dynamic_calls
            final String? ctorName = ctor?.name as String?;
            if (ctorName != null && ctorName.isNotEmpty && ctorName != 'new') {
              return ctorName;
            }
            if (ctorName != null) return null;
          } catch (_) {
            // ignore: older analyzer without constructorInvocation
          }
        }
      }
    }
    return null;
  }

  List<Object?>? _readVariants({
    required DartObject? propValue,
    required AnnotationArgs? args,
    required String fieldName,
    required bool isAction,
    required bool isCall,
    required Element element,
  }) {
    final DartObject? variantsObj = propValue?.getField('variants');
    final List<DartObject>? dartList =
        variantsObj != null && !variantsObj.isNull
        ? variantsObj.toListValue()
        : null;
    if (dartList != null && !dartList.any(_hasUnresolvedFunctionCall)) {
      final List<Object?> out = <Object?>[];
      for (final DartObject item in dartList) {
        out.add(
          _a2uiSchemaToJson(
            item,
            fieldName: fieldName,
            isAction: isAction,
            isCall: isCall,
            element: element,
          ),
        );
      }
      return out;
    }
    // AST fallback: variants: [ ... ] as literal expressions.
    final Expression? expr = args?.named('variants');
    // A top-level const identifier (e.g. `_kPassthroughVariants`).
    if (expr != null && expr is! ListLiteral) {
      final DartObject? constVal = _constantValueOfExpression(expr);
      if (constVal != null && !constVal.isNull) {
        final List<DartObject>? list = constVal.toListValue();
        if (list != null) {
          final List<Object?> out = <Object?>[];
          for (final DartObject item in list) {
            out.add(
              _a2uiSchemaToJson(
                item,
                fieldName: fieldName,
                isAction: isAction,
                isCall: isCall,
                element: element,
              ),
            );
          }
          return out;
        }
      }
    }
    if (expr is ListLiteral) {
      if (expr.elements.isEmpty) return <Object?>[];
      // Best-effort: try const-evaluating each element, then fall back to
      // folding constructor calls (A2uiSchema.raw/ref/functionCall/...) off
      // the declaration AST.
      final List<Object?> out = <Object?>[];
      for (final CollectionElement e in expr.elements) {
        if (e is! Expression) {
          throw InvalidGenerationSourceError(
            'Field "$fieldName" declares a variants entry the reader could not fold.',
            element: element,
          );
        }
        final DartObject? v = _constantValueOfExpression(e);
        if (v != null && !v.isNull && !_hasUnresolvedFunctionCall(v)) {
          out.add(
            _a2uiSchemaToJson(
              v,
              fieldName: fieldName,
              isAction: isAction,
              isCall: isCall,
              element: element,
            ),
          );
          continue;
        }
        final Map<String, Object?>? schema = _a2uiSchemaFromExpression(
          e,
          fieldName: fieldName,
          isAction: isAction,
          isCall: isCall,
          element: element,
        );
        if (schema == null) {
          throw InvalidGenerationSourceError(
            'Field "$fieldName" declares a variants entry the reader could not fold.',
            element: element,
          );
        }
        out.add(schema);
      }
      return out;
    }
    if (dartList != null) {
      return <Object?>[
        for (final DartObject item in dartList)
          _a2uiSchemaToJson(
            item,
            fieldName: fieldName,
            isAction: isAction,
            isCall: isCall,
            element: element,
          ),
      ];
    }
    if (args?.fields.containsKey('variants') == true &&
        args?.fields['variants'] == null &&
        args?.named('variants') != null) {
      // declared but couldn't fold
      throw InvalidGenerationSourceError(
        'Field "$fieldName" declares variants the reader could not fold.',
        element: element,
      );
    }
    return null;
  }

  /// Whether [value] is, or nests, an `A2uiSchema.functionCall` whose `spec` the
  /// analyzer could not fold. That happens when the spec names a generated
  /// `$Class.spec` from another library, which build_runner does not expose
  /// while the same builder is still writing it.
  bool _hasUnresolvedFunctionCall(DartObject value) {
    final DartType? type = value.type;
    final String? typeName = type is InterfaceType ? type.element.name : null;
    if (typeName == 'A2uiFunctionCallSchema') {
      final DartObject? spec = value.getField('spec');
      return spec == null || spec.isNull;
    }
    if (typeName == 'A2uiOneOfSchema' ||
        typeName == 'A2uiAllOfSchema' ||
        typeName == 'A2uiAnyOfSchema') {
      final List<DartObject>? alternatives = value
          .getField('alternatives')
          ?.toListValue();
      return alternatives != null &&
          alternatives.any(_hasUnresolvedFunctionCall);
    }
    return false;
  }

  /// The `FunctionSpec` a `functionCall(spec)` argument [specExpr] denotes: the
  /// constant when the analyzer folds it, otherwise the source-level fold of the
  /// referenced `spec` field.
  FunctionSpec? _functionSpecOfSpecExpression(
    Expression specExpr, {
    required String fieldName,
    required Element element,
  }) {
    final DartObject? specObj = _constantValueOfExpression(specExpr);
    if (specObj != null && !specObj.isNull) {
      final FunctionSpec? folded = functionSpecFromObject(
        specObj,
        fieldName: fieldName,
      );
      if (folded != null) return folded;
    }
    return _functionSpecFromExpression(
      specExpr,
      fieldName: fieldName,
      contextLibrary: element.library,
    );
  }

  A2uiFunctionReturn? _functionReturnFromModel(FunctionModel model) {
    if (!model.returnTypeDeclared) return null;
    final String? variant = model.declaredReturnVariant;
    if (variant == null) return null;
    return switch (variant) {
      'string' => const A2uiFunctionReturn.string(),
      'number' => const A2uiFunctionReturn.number(),
      'boolean' => const A2uiFunctionReturn.boolean(),
      'array' => const A2uiFunctionReturn.array(),
      'any' => const A2uiFunctionReturn.any(),
      'void_' => const A2uiFunctionReturn.void_(),
      'validationResult' => const A2uiFunctionReturn.validationResult(),
      'object' => const A2uiFunctionReturn.object(),
      _ => null,
    };
  }

  /// The `FunctionSpec` the generator emits for the `@A2uiGenFunction` class
  /// [functionClass], rebuilt from its source the same way `emitFunction` builds
  /// its `static const spec`. Used for `$Class.spec` references whose generated
  /// part is not readable from this build step.
  FunctionSpec? _functionSpecFromFunctionClass(InterfaceElement functionClass) {
    if (annotationValue(functionClass, 'A2uiGenFunction') == null) return null;
    final RefClassResolver? savedResolver = refClassResolver;
    try {
      final FunctionModel model = PropsReader().readFunction(functionClass);
      return FunctionSpec(
        model.functionName,
        SchemaAssembler().emitArgs(model, traits: model.traits),
        returnType: _functionReturnFromModel(model),
        description: model.description,
        allowedCallers: model.allowedCallers,
        requiresUserActivation: model.requiresUserActivation,
      );
    } finally {
      refClassResolver = savedResolver;
    }
  }

  List<FunctionSpec> _extractFunctionSpecsFromVariants({
    required DartObject? propValue,
    required AnnotationArgs? args,
    required String fieldName,
    required Element element,
  }) {
    final List<FunctionSpec> out = <FunctionSpec>[];
    final DartObject? variantsObj = propValue?.getField('variants');
    final List<DartObject>? dartList =
        variantsObj != null && !variantsObj.isNull
        ? variantsObj.toListValue()
        : null;
    if (dartList != null && !dartList.any(_hasUnresolvedFunctionCall)) {
      for (final DartObject item in dartList) {
        _collectFunctionSpecs(
          item,
          out,
          fieldName: fieldName,
          element: element,
        );
      }
      return out;
    }
    // AST route.
    final Expression? expr = args?.named('variants');
    if (expr == null && dartList != null) {
      for (final DartObject item in dartList) {
        _collectFunctionSpecs(
          item,
          out,
          fieldName: fieldName,
          element: element,
        );
      }
      return out;
    }
    List<Expression> elements = <Expression>[];
    if (expr is ListLiteral) {
      for (final CollectionElement e in expr.elements) {
        if (e is Expression) elements.add(e);
      }
    } else if (expr != null) {
      final DartObject? constVal = _constantValueOfExpression(expr);
      if (constVal != null && !constVal.isNull) {
        final List<DartObject>? list = constVal.toListValue();
        if (list != null) {
          for (final DartObject item in list) {
            _collectFunctionSpecs(
              item,
              out,
              fieldName: fieldName,
              element: element,
            );
          }
          return out;
        }
      }
    }
    for (final Expression e in elements) {
      String? ctorName;
      ArgumentList? argList;
      if (e is InstanceCreationExpression) {
        ctorName = e.constructorName.name?.name;
        argList = e.argumentList;
      } else if (e is MethodInvocation) {
        ctorName = e.methodName.name;
        argList = e.argumentList;
      }
      if (ctorName != 'functionCall' || argList == null) {
        final DartObject? constant = _constantValueOfExpression(e);
        if (constant != null && !constant.isNull) {
          _collectFunctionSpecs(
            constant,
            out,
            fieldName: fieldName,
            element: element,
          );
        }
        continue;
      }
      Expression? specExpr;
      for (final Argument a in argList.arguments) {
        if (a is NamedArgument && a.name.lexeme == 'spec') {
          specExpr = a.argumentExpression;
        } else {
          specExpr ??= a.argumentExpression;
        }
      }
      if (specExpr == null) continue;
      final FunctionSpec? spec = _functionSpecOfSpecExpression(
        specExpr,
        fieldName: fieldName,
        element: element,
      );
      if (spec == null) {
        throw InvalidGenerationSourceError(
          'Field "$fieldName" declares an A2uiSchema.functionCall variant the reader could not fold.',
          element: element,
        );
      }
      out.add(spec);
    }
    return out;
  }

  void _collectFunctionSpecs(
    DartObject value,
    List<FunctionSpec> out, {
    required String fieldName,
    required Element element,
  }) {
    final InterfaceType? t = value.type is InterfaceType
        ? value.type as InterfaceType
        : null;
    final String? typeName = t?.element.name;
    if (typeName == 'A2uiFunctionCallSchema') {
      final DartObject? specObj = value.getField('spec');
      final FunctionSpec? spec = functionSpecFromObject(
        specObj,
        fieldName: fieldName,
      );
      if (spec == null) {
        throw InvalidGenerationSourceError(
          'Field "$fieldName" declares an A2uiSchema.functionCall variant the reader could not fold.',
          element: element,
        );
      }
      out.add(spec);
      return;
    }
    if (typeName == 'A2uiOneOfSchema' ||
        typeName == 'A2uiAllOfSchema' ||
        typeName == 'A2uiAnyOfSchema') {
      final List<DartObject>? list = value
          .getField('alternatives')
          ?.toListValue();
      if (list != null) {
        for (final DartObject item in list) {
          _collectFunctionSpecs(
            item,
            out,
            fieldName: fieldName,
            element: element,
          );
        }
      }
    }
  }

  Object? _a2uiSchemaToJson(
    DartObject value, {
    required String fieldName,
    required bool isAction,
    required bool isCall,
    required Element element,
  }) {
    final InterfaceType? t = value.type is InterfaceType
        ? value.type as InterfaceType
        : null;
    final String? typeName = t?.element.name;
    if (typeName == 'A2uiRefSchema') {
      final DartObject? refObj = value.getField('ref');
      String? ref = refObj?.getField('_ref')?.toStringValue();
      ref ??= refObj?.getField('ref')?.toStringValue();
      // Some stand-ins store the ref string directly.
      ref ??= refObj?.toStringValue();
      if (ref == null) {
        throw InvalidGenerationSourceError(
          'Field "$fieldName" declares an A2uiSchema.ref variant the reader could not fold.',
          element: element,
        );
      }
      // If we accidentally got the whole object string, ignore.
      if (ref.startsWith('Instance of') || ref.contains('A2uiGenRef')) {
        ref = null;
      }
      if (ref == null) {
        throw InvalidGenerationSourceError(
          'Field "$fieldName" declares an A2uiSchema.ref variant the reader could not fold.',
          element: element,
        );
      }
      return <String, Object?>{r'$ref': ref};
    }
    if (typeName == 'A2uiFunctionCallSchema') {
      if (!isCall) {
        throw InvalidGenerationSourceError(
          'Field "$fieldName" declares an A2uiSchema.functionCall variant but it is not a call role; functionCall variants are valid only in call variants.',
          element: element,
        );
      }
      final DartObject? specObj = value.getField('spec');
      final FunctionSpec? spec = functionSpecFromObject(
        specObj,
        fieldName: fieldName,
      );
      if (spec == null) {
        throw InvalidGenerationSourceError(
          'Field "$fieldName" declares an A2uiSchema.functionCall variant the reader could not fold.',
          element: element,
        );
      }
      return <String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{
          r'$call': <String, Object?>{'const': spec.name},
          'args': spec.argumentSchemaMap,
        },
        'required': <Object?>[r'$call', 'args'],
        'additionalProperties': false,
      };
    }
    if (typeName == 'A2uiRawSchema') {
      final DartObject? mapObj = value.getField('map');
      final Map<String, Object?>? map = mapObj == null
          ? null
          : _dartObjectToStringKeyMap(mapObj);
      if (map == null) {
        throw InvalidGenerationSourceError(
          'Field "$fieldName" declares an A2uiSchema.raw variant the reader could not fold.',
          element: element,
        );
      }
      // role-incompatible: raw is fine for either? but functionCall is restricted.
      return map;
    }
    if (typeName == 'A2uiOneOfSchema' ||
        typeName == 'A2uiAllOfSchema' ||
        typeName == 'A2uiAnyOfSchema') {
      final DartObject? alts = value.getField('alternatives');
      final List<DartObject>? list = alts?.toListValue();
      if (list == null) {
        throw InvalidGenerationSourceError(
          'Field "$fieldName" declares an A2uiSchema composition variant the reader could not fold.',
          element: element,
        );
      }
      final String key = typeName == 'A2uiOneOfSchema'
          ? 'oneOf'
          : typeName == 'A2uiAllOfSchema'
          ? 'allOf'
          : 'anyOf';
      return <String, Object?>{
        key: <Object?>[
          for (final DartObject item in list)
            _a2uiSchemaToJson(
              item,
              fieldName: fieldName,
              isAction: isAction,
              isCall: isCall,
              element: element,
            ),
        ],
      };
    }
    // Fallback: try toJson() is not possible from DartObject; try reading as raw map-like.
    throw InvalidGenerationSourceError(
      'Field "$fieldName" declares an A2uiSchema variant of unsupported type "${typeName ?? value.type}"; use A2uiSchema.ref/functionCall/raw/oneOf/allOf/anyOf.',
      element: element,
    );
  }

  /// Folds an `A2uiSchema` constructor call off the declaration AST into the
  /// JSON-Schema map it denotes, mirroring [_a2uiSchemaToJson] but operating on
  /// expressions rather than [DartObject]s. Returns null when the expression
  /// cannot be represented.
  Map<String, Object?>? _a2uiSchemaFromExpression(
    Expression expression, {
    required String fieldName,
    required bool isAction,
    required bool isCall,
    required Element element,
  }) {
    // Resolve the constructor name and argument list from either an instance
    // creation (`A2uiSchema.raw(...)`) or a method invocation
    // (`A2uiSchema.raw(...)` parsed as a call) — the V1 AST view.
    String? ctorName;
    ArgumentList? args;
    if (expression is InstanceCreationExpression) {
      ctorName = expression.constructorName.name?.name;
      args = expression.argumentList;
    } else if (expression is MethodInvocation) {
      ctorName = expression.methodName.name;
      args = expression.argumentList;
    } else {
      // A bare identifier / property access: resolve to a DartObject first.
      final DartObject? v = _constantValueOfExpression(expression);
      if (v != null && !v.isNull) {
        final Object? converted = _a2uiSchemaToJson(
          v,
          fieldName: fieldName,
          isAction: isAction,
          isCall: isCall,
          element: element,
        );
        if (converted is Map<String, Object?>) return converted;
        return null;
      }
      return null;
    }
    final ArgumentList argList = args;
    Expression? argNamed(String name) {
      for (final Argument a in argList.arguments) {
        if (a is NamedArgument && a.name.lexeme == name) {
          return a.argumentExpression;
        }
      }
      return argList.arguments.isNotEmpty
          ? argList.arguments.first.argumentExpression
          : null;
    }

    if (ctorName == 'raw') {
      final Expression? mapExpr = argNamed('map');
      if (mapExpr == null) return null;
      final Object? evaluated = evaluateExpression(mapExpr);
      if (evaluated is! Map) return null;
      return Map<String, Object?>.from(evaluated);
    }
    if (ctorName == 'ref') {
      final Expression? refExpr = argNamed('ref');
      if (refExpr == null) return null;
      final Map<String, Object?>? ref = refFromExpression(refExpr, fieldName);
      if (ref == null) return null;
      return ref;
    }
    if (ctorName == 'functionCall') {
      final Expression? specExpr = argNamed('spec');
      if (specExpr == null) return null;
      final FunctionSpec? spec = _functionSpecOfSpecExpression(
        specExpr,
        fieldName: fieldName,
        element: element,
      );
      if (spec == null) return null;
      if (!isCall) {
        throw InvalidGenerationSourceError(
          'Field "$fieldName" declares an A2uiSchema.functionCall variant but it is not a call role; functionCall variants are valid only in call variants.',
          element: element,
        );
      }
      return <String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{
          r'$call': <String, Object?>{'const': spec.name},
          'args': spec.argumentSchemaMap,
        },
        'required': <Object?>[r'$call', 'args'],
        'additionalProperties': false,
      };
    }
    if (ctorName == 'oneOf' || ctorName == 'allOf' || ctorName == 'anyOf') {
      final Expression? altExpr = argNamed('alternatives');
      if (altExpr is! ListLiteral) return null;
      final List<Object?> out = <Object?>[];
      for (final CollectionElement item in altExpr.elements) {
        if (item is! Expression) return null;
        final Map<String, Object?>? schema = _a2uiSchemaFromExpression(
          item,
          fieldName: fieldName,
          isAction: isAction,
          isCall: isCall,
          element: element,
        );
        if (schema == null) return null;
        out.add(schema);
      }
      final String key = ctorName == 'oneOf'
          ? 'oneOf'
          : ctorName == 'allOf'
          ? 'allOf'
          : 'anyOf';
      return <String, Object?>{key: out};
    }
    return null;
  }

  /// Reads a codec expression (D13): static data from constant evaluation, `T`
  /// from the `A2uiCodec<T>` supertype, runtime reference from the expression's
  /// source text.
  CodecRef? _readCodecArg({
    required DartObject? constant,
    required Expression? expression,
    required String className,
    required String fieldName,
    required Element element,
  }) {
    final bool declared =
        (constant != null && !constant.isNull) || expression != null;
    if (!declared) return null;
    final String runtimeExpression = expression == null
        ? ''
        : _reader.verbatimSource(expression);
    if (runtimeExpression.isEmpty) {
      throw InvalidGenerationSourceError(
        'The @A2uiGenProp on field "$fieldName" of @A2uiGenProps class '
        '"$className" declares a codec: but the codec expression could not be '
        'read. Provide a const A2uiCodec expression that resolves at the top '
        'level of the host library (for example `codec: string`).',
        element: element,
      );
    }

    // D13: runtime reference must resolve at top level of the host library.
    _checkTopLevelCodecExpression(
      expression!,
      className: className,
      fieldName: fieldName,
      element: element,
    );

    if (constant == null || constant.isNull) {
      // Expression present but constant not evaluable.
      // Try to recover a constant from the element model for simple identifiers.
      final DartObject? recovered = _constantValueOfExpression(expression);
      if (recovered == null || recovered.isNull) {
        throw InvalidGenerationSourceError(
          'The @A2uiGenProp on field "$fieldName" of @A2uiGenProps class '
          '"$className" declares codec: $runtimeExpression, but the codec is '
          'not a const value the generator can evaluate. Make the codec a '
          'const expression (a top-level const or a const constructor '
          'invocation) that resolves at the top level of the host library.',
          element: element,
        );
      }
      return _codecRefFromConstant(
        recovered,
        runtimeExpression: runtimeExpression,
        expression: expression,
        className: className,
        fieldName: fieldName,
        element: element,
      );
    }

    return _codecRefFromConstant(
      constant,
      runtimeExpression: runtimeExpression,
      expression: expression,
      className: className,
      fieldName: fieldName,
      element: element,
    );
  }

  CodecRef _codecRefFromConstant(
    DartObject constant, {
    required String runtimeExpression,
    required Expression? expression,
    required String className,
    required String fieldName,
    required Element element,
  }) {
    final InterfaceType? codecType = _a2uiCodecSupertype(constant.type);
    if (codecType == null) {
      final String actual = constant.type?.getDisplayString() ?? '<unknown>';
      throw InvalidGenerationSourceError(
        'The @A2uiGenProp on field "$fieldName" of @A2uiGenProps class '
        '"$className" declares codec: $runtimeExpression, but $actual does '
        'not implement A2uiCodec<T>. Use a codec that extends A2uiCodec<T> '
        '(for example a shipped const like `string`, or a user codec class '
        'extending A2uiCodec<T>).',
        element: element,
      );
    }

    final String typeArgument = codecType.typeArguments.isNotEmpty
        ? codecType.typeArguments.first.getDisplayString()
        : 'Object?';
    final InterfaceElement? codecClass = constant.type is InterfaceType
        ? (constant.type as InterfaceType).element
        : null;
    final String codecClassName = codecClass?.name ?? '<unknown>';

    final CodecRefKind kind = _codecKind(
      constant,
      codecClass,
      expression: expression,
    );

    // Read static schema (D13).
    final Map<String, Object?> schema = _readCodecSchema(
      constant,
      kind: kind,
      codecClass: codecClass,
      codecClassName: codecClassName,
      className: className,
      fieldName: fieldName,
      element: element,
    );

    return CodecRef(
      kind: kind,
      schema: schema,
      typeArgument: typeArgument,
      runtimeExpression: runtimeExpression,
      codecClassName: codecClassName,
    );
  }

  CodecRefKind _codecKind(
    DartObject constant,
    InterfaceElement? codecClass, {
    Expression? expression,
  }) {
    if (codecClass != null) {
      if (a2uiExactCodecChecker.isExactly(codecClass) ||
          a2uiExactCodecChecker.isAssignableFrom(codecClass)) {
        return CodecRefKind.exactWrapper;
      }
      if (a2uiConstrainedCodecChecker.isExactly(codecClass) ||
          a2uiConstrainedCodecChecker.isAssignableFrom(codecClass)) {
        return CodecRefKind.constrainedWrapper;
      }
      final String uri = codecClass.library.uri.toString();
      // Shipped: declared in the canonical annotation package.
      if (uri.startsWith('package:a2uigen_annotation/')) {
        return CodecRefKind.shippedConstant;
      }
      // A codec class declared in a generated .a2ui.g.dart library is a
      // generated constant (the class and its const live in the generated part).
      if (uri.endsWith('.a2ui.g.dart')) {
        return CodecRefKind.generatedConstant;
      }
    }
    // Generated constant: a top-level/static const variable declared in a
    // generated .a2ui.g.dart library/part.
    final VariableElement? variable =
        constant.variable ?? _variableOfExpression(expression);
    if (variable != null) {
      final String vUri = variable.library?.uri.toString() ?? '';
      if (vUri.endsWith('.a2ui.g.dart')) {
        return CodecRefKind.generatedConstant;
      }
    }
    return CodecRefKind.userLeaf;
  }

  Map<String, Object?> _readCodecSchema(
    DartObject constant, {
    required CodecRefKind kind,
    required InterfaceElement? codecClass,
    required String codecClassName,
    required String className,
    required String fieldName,
    required Element element,
  }) {
    // D13: "A leaf codec whose `schema` is not a final field set by a const
    // constructor is a build error..." Wrappers and shipped constants are
    // exempt (wrappers have known shapes; shipped constants are package-owned).
    if (kind == CodecRefKind.userLeaf ||
        kind == CodecRefKind.generatedConstant) {
      _checkLeafSchemaFinalField(
        constant,
        codecClass: codecClass,
        codecClassName: codecClassName,
        className: className,
        fieldName: fieldName,
        element: element,
      );
    }

    final Map<String, Object?>? schema = _readSchemaMapFromCodecConstant(
      constant,
      codecClass: codecClass,
      kind: kind,
    );
    if (schema != null) return schema;

    throw InvalidGenerationSourceError(
      'The @A2uiGenProp on field "$fieldName" of @A2uiGenProps class '
      '"$className" declares codec: $codecClassName, but the codec\'s '
      '`schema` could not be read as a const map. Make `schema` a final field '
      'initialized by a const constructor with a const map value (or use a '
      'shipped/wrapper codec).',
      element: element,
    );
  }

  Map<String, Object?>? _readSchemaMapFromCodecConstant(
    DartObject constant, {
    required InterfaceElement? codecClass,
    required CodecRefKind kind,
  }) {
    final DartObject? schemaField = constant.getField('schema');
    final Map<String, Object?>? direct = schemaField == null
        ? null
        : _dartObjectToStringKeyMap(schemaField);
    if (direct != null) return direct;

    // `DartObject.getField` reads instance-field state only; shipped codecs and
    // `A2uiConstrainedCodec` expose `schema` as a getter. Handle those shapes.
    if (kind == CodecRefKind.constrainedWrapper) {
      final DartObject? inner = constant.getField('inner');
      final DartObject? traits = constant.getField('traits');
      final Map<String, Object?>? innerSchema = inner == null || inner.isNull
          ? null
          : _readSchemaMapFromCodecObject(inner);
      final Map<String, Object?>? traitsMap = traits == null || traits.isNull
          ? null
          : _dartObjectToStringKeyMap(traits);
      if (innerSchema != null && traitsMap != null) {
        return <String, Object?>{...innerSchema, ...traitsMap};
      }
    }

    return _readSchemaFromGetterDeclaration(constant, codecClass);
  }

  Map<String, Object?>? _readSchemaMapFromCodecObject(DartObject constant) {
    final DartObject? schemaField = constant.getField('schema');
    final Map<String, Object?>? direct = schemaField == null
        ? null
        : _dartObjectToStringKeyMap(schemaField);
    if (direct != null) return direct;

    final InterfaceElement? codecClass = constant.type is InterfaceType
        ? (constant.type as InterfaceType).element
        : null;
    final CodecRefKind kind = _codecKind(constant, codecClass);
    if (kind == CodecRefKind.constrainedWrapper) {
      final DartObject? inner = constant.getField('inner');
      final DartObject? traits = constant.getField('traits');
      final Map<String, Object?>? innerSchema = inner == null || inner.isNull
          ? null
          : _readSchemaMapFromCodecObject(inner);
      final Map<String, Object?>? traitsMap = traits == null || traits.isNull
          ? null
          : _dartObjectToStringKeyMap(traits);
      if (innerSchema != null && traitsMap != null) {
        return <String, Object?>{...innerSchema, ...traitsMap};
      }
    }
    return _readSchemaFromGetterDeclaration(constant, codecClass);
  }

  Map<String, Object?>? _readSchemaFromGetterDeclaration(
    DartObject constant,
    InterfaceElement? codecClass,
  ) {
    final InterfaceElement? klass =
        codecClass ??
        (constant.type is InterfaceType
            ? (constant.type as InterfaceType).element
            : null);
    if (klass == null) return null;
    PropertyAccessorElement? getter;
    for (final PropertyAccessorElement accessor in klass.getters) {
      if (accessor.name == 'schema') {
        getter = accessor;
        break;
      }
    }
    if (getter == null) {
      for (final InterfaceType supertype in klass.allSupertypes) {
        for (final PropertyAccessorElement accessor
            in supertype.element.getters) {
          if (accessor.name == 'schema') {
            getter = accessor;
            break;
          }
        }
        if (getter != null) break;
      }
    }
    if (getter == null) return null;
    // A synthetic accessor backs a real field (handled by getField). Only an
    // explicit getter declaration needs AST-based evaluation.
    final AstNode? node = _reader.declarationNode(getter);
    if (node is! MethodDeclaration) return null;
    Expression? expr;
    final FunctionBody body = node.body;
    if (body is ExpressionFunctionBody) {
      expr = body.expression;
    } else if (body is BlockFunctionBody) {
      final NodeList<Statement> statements = body.block.statements;
      if (statements.length == 1 && statements.first is ReturnStatement) {
        expr = (statements.first as ReturnStatement).expression;
      }
    }
    if (expr == null) return null;

    final DartObject? value = _constantValueOfExpression(expr);
    if (value != null && !value.isNull) {
      return _dartObjectToStringKeyMap(value);
    }
    // Fallback: resolve a simple identifier by name in the declaring library
    // (the getter body AST may be parsed without resolved elements).
    if (expr is SimpleIdentifier) {
      final LibraryElement lib = getter.library;
      for (final VariableElement v in lib.topLevelVariables) {
        if (v.name == expr.name && v.isConst) {
          final DartObject? vConst = v.computeConstantValue();
          if (vConst != null && !vConst.isNull) {
            return _dartObjectToStringKeyMap(vConst);
          }
        }
      }
    }
    final Object? folded = evaluateExpression(expr);
    if (folded is Map) {
      return <String, Object?>{
        for (final MapEntry<Object?, Object?> entry in folded.entries)
          '${entry.key}': entry.value,
      };
    }
    return null;
  }

  void _checkLeafSchemaFinalField(
    DartObject constant, {
    required InterfaceElement? codecClass,
    required String codecClassName,
    required String className,
    required String fieldName,
    required Element element,
  }) {
    final InterfaceElement? klass =
        codecClass ??
        (constant.type is InterfaceType
            ? (constant.type as InterfaceType).element
            : null);
    if (klass == null) return;
    // If the class is the abstract base itself, nothing to check.
    if (a2uiCodecChecker.isExactly(klass)) return;
    // Find the `schema` field.
    final FieldElement? schemaField = _findField(klass, 'schema');
    if (schemaField == null) {
      // May be a getter-only schema (computed) - which is not allowed for leaf.
      throw InvalidGenerationSourceError(
        'The @A2uiGenProp on field "$fieldName" of @A2uiGenProps class '
        '"$className" declares codec: $codecClassName, but $codecClassName '
        'does not declare a `schema` field. A leaf codec\'s `schema` must be a '
        'final field set by a const constructor. Declare '
        '`final Map<String, Object?> schema;` and initialize it from the const '
        'constructor.',
        element: element,
      );
    }
    if (!schemaField.isFinal) {
      throw InvalidGenerationSourceError(
        'The @A2uiGenProp on field "$fieldName" of @A2uiGenProps class '
        '"$className" declares codec: $codecClassName, but the `schema` field '
        'of $codecClassName is not final. A leaf codec\'s `schema` must be a '
        'final field set by a const constructor. Declare `schema` as '
        '`final Map<String, Object?> schema;` and initialize it from a const '
        'constructor.',
        element: element,
      );
    }
    // Ensure the declaring constructor is const. We check that the class has at
    // least one const constructor (the one that sets the field).
    final bool hasConstCtor = klass.constructors.any(
      (ConstructorElement c) => c.isConst,
    );
    if (!hasConstCtor) {
      throw InvalidGenerationSourceError(
        'The @A2uiGenProp on field "$fieldName" of @A2uiGenProps class '
        '"$className" declares codec: $codecClassName, but $codecClassName has '
        'no const constructor. A leaf codec\'s `schema` must be a final field '
        'set by a const constructor. Add a const constructor that initializes '
        '`schema`.',
        element: element,
      );
    }
  }

  FieldElement? _findField(InterfaceElement klass, String name) {
    for (final FieldElement field in klass.fields) {
      if (field.name == name && field.isFinal) return field;
    }
    for (final InterfaceType supertype in klass.allSupertypes) {
      for (final FieldElement field in supertype.element.fields) {
        if (field.name == name && field.isFinal) return field;
      }
    }
    return null;
  }

  Map<String, Object?>? _dartObjectToStringKeyMap(DartObject object) {
    final Object? plain = dartObjectToPlain(object);
    if (plain is Map) {
      return <String, Object?>{
        for (final MapEntry<Object?, Object?> entry in plain.entries)
          '${entry.key}': entry.value,
      };
    }
    return null;
  }

  InterfaceType? _a2uiCodecSupertype(DartType? type) {
    if (type is! InterfaceType) return null;
    if (a2uiCodecChecker.isExactly(type.element)) return type;
    for (final InterfaceType supertype in type.allSupertypes) {
      if (a2uiCodecChecker.isExactly(supertype.element)) return supertype;
    }
    return null;
  }

  DartObject? _constantValueOfExpression(Expression expression) {
    // Try to read constant from a simple/prefixed identifier or property access.
    final Element? element = switch (expression) {
      final SimpleIdentifier id => id.element,
      final PrefixedIdentifier id => id.element,
      final PropertyAccess access => access.propertyName.element,
      _ => null,
    };
    if (element is PropertyAccessorElement) {
      final VariableElement variable = element.variable;
      if (variable.isConst) {
        return variable.computeConstantValue();
      }
    }
    if (element is VariableElement && element.isConst) {
      return element.computeConstantValue();
    }
    // Fallback: parsed AST may have unresolved elements; resolve by name.
    if (expression is PrefixedIdentifier) {
      final String prefix = expression.prefix.name;
      final String name = expression.identifier.name;
      final LibraryElement? lib = library;
      if (lib != null) {
        for (final LibraryElement visible in visibleLibraries(lib)) {
          for (final InterfaceElement cls in visible.classes) {
            if (cls.name != prefix) continue;
            for (final FieldElement field in cls.fields) {
              if (field.name != name) continue;
              if (!field.isConst) continue;
              final DartObject? value = field.computeConstantValue();
              if (value != null) return value;
            }
          }
        }
      }
    }
    if (expression is SimpleIdentifier) {
      final VariableElement? variable = _topLevelConstByName(expression.name);
      if (variable != null) return variable.computeConstantValue();
    }
    if (expression is PrefixedIdentifier) {
      final VariableElement? variable = _topLevelConstByName(
        expression.identifier.name,
      );
      if (variable != null) return variable.computeConstantValue();
    }
    if (expression is PropertyAccess) {
      final VariableElement? variable = _topLevelConstByName(
        expression.propertyName.name,
      );
      if (variable != null) return variable.computeConstantValue();
      final String? targetName = expression.target is SimpleIdentifier
          ? (expression.target as SimpleIdentifier).name
          : null;
      if (targetName != null) {
        final LibraryElement? lib = library;
        if (lib != null) {
          for (final LibraryElement visible in visibleLibraries(lib)) {
            for (final InterfaceElement cls in visible.classes) {
              if (cls.name != targetName) continue;
              for (final FieldElement field in cls.fields) {
                if (field.name != expression.propertyName.name) continue;
                if (!field.isConst) continue;
                final DartObject? value = field.computeConstantValue();
                if (value != null) return value;
              }
            }
          }
        }
      }
    }
    return null;
  }

  VariableElement? _topLevelConstByName(String name) {
    final LibraryElement? lib = library;
    if (lib == null) return null;
    for (final LibraryElement visible in visibleLibraries(lib)) {
      for (final VariableElement v in visible.topLevelVariables) {
        if (v.name == name && v.isConst) return v;
      }
    }
    return null;
  }

  VariableElement? _variableOfExpression(Expression? expression) {
    if (expression == null) return null;
    final Element? element = switch (expression) {
      final SimpleIdentifier id => id.element,
      final PrefixedIdentifier id => id.element,
      final PropertyAccess access => access.propertyName.element,
      _ => null,
    };
    if (element is PropertyAccessorElement) {
      return element.variable;
    }
    if (element is VariableElement) return element;
    return null;
  }

  void _checkTopLevelCodecExpression(
    Expression expression, {
    required String className,
    required String fieldName,
    required Element element,
  }) {
    // D13: "The runtime reference is the source text of the argument
    // expression, repeated verbatim in the part file, so the expression must
    // resolve at the top level of the host library."
    // Accept: simple identifier, prefixed identifier, property access on a
    // top-level/prefixed name, or a const constructor invocation whose
    // constructor is top-level (e.g. A2uiExactCodec(...)) — but note: a const
    // constructor invocation is also a valid expression (its source text is
    // repeated verbatim). The key constraint is "resolves at top level of the
    // host library" - so no private/local references.
    if (expression is SimpleIdentifier ||
        expression is PrefixedIdentifier ||
        expression is PropertyAccess ||
        expression is InstanceCreationExpression ||
        expression is ConstructorReference ||
        expression is FunctionReference) {
      // For identifiers/property access, ensure it resolves to a top-level/static
      // element (not a local variable/parameter).
      if (expression is SimpleIdentifier) {
        final Element? el = expression.element;
        if (el is LocalVariableElement || el is FormalParameterElement) {
          throw InvalidGenerationSourceError(
            'The @A2uiGenProp on field "$fieldName" of @A2uiGenProps class '
            '"$className" declares codec: ${expression.toSource()}, but the '
            'expression is not a top-level reference. The codec expression is '
            'repeated verbatim in the generated part file, so use a top-level '
            'const or a static const that resolves at the top level of the '
            'host library.',
            element: element,
          );
        }
      }
      return;
    }
    // An index expression (e.g. `list[0]`) is not a top-level codec reference
    // and must not be accepted even if its constant folds.
    if (expression is IndexExpression) {
      throw InvalidGenerationSourceError(
        'The @A2uiGenProp on field "$fieldName" of @A2uiGenProps class '
        '"$className" declares codec: ${expression.toSource()}, but the '
        'expression is not a top-level codec reference. The codec expression is '
        'repeated verbatim in the generated part file, so use a top-level const, '
        'a prefixed top-level const, or a const constructor invocation that '
        'resolves at the top level of the host library.',
        element: element,
      );
    }
    // Other expression shapes (method invocation, etc.) - reject as not a
    // verbatim top-level reference we can safely repeat.
    // But MethodInvocation can appear for const constructors in unresolved AST;
    // allow it if it looks like a const constructor invocation.
    if (expression is MethodInvocation) {
      // A const-like constructor invocation in parsed form; allow.
      return;
    }
    throw InvalidGenerationSourceError(
      'The @A2uiGenProp on field "$fieldName" of @A2uiGenProps class '
      '"$className" declares codec: ${expression.toSource()}, but the '
      'expression is not a top-level codec reference. The codec expression is '
      'repeated verbatim in the generated part file, so use a top-level const, '
      'a prefixed top-level const, or a const constructor invocation that '
      'resolves at the top level of the host library.',
      element: element,
    );
  }

  /// Reads the `codecs:` list from [annotationName] on [element] (D13/D9).
  ///
  /// Returns an empty list when the annotation carries no `codecs:` argument.
  /// Each element is read as a codec expression; errors name [className] and the
  /// `codecs` argument.
  List<CodecRef> readCodecsList(
    Element element,
    String annotationName, {
    required String className,
  }) {
    final DartObject? value = annotationValue(element, annotationName);
    final AnnotationArgs? args = hasAnnotationAst(element, annotationName)
        ? _annotationArgumentsForElement(element, annotationName)
        : null;
    // Also try to get args when constant exists but we need expressions.
    final AnnotationArgs? astArgs =
        args ?? _annotationArgumentsForElement(element, annotationName);
    final DartObject? codecsField = value?.getField('codecs');
    final List<DartObject>? constList = codecsField?.toListValue();
    final Expression? listExpr = astArgs?.named('codecs');
    final List<Expression> exprElements = <Expression>[];
    if (listExpr is ListLiteral) {
      for (final CollectionElement el in listExpr.elements) {
        if (el is Expression) exprElements.add(el);
      }
    }
    if (constList == null && exprElements.isEmpty) {
      // No codecs arg present.
      return const <CodecRef>[];
    }
    final int count = exprElements.isNotEmpty
        ? exprElements.length
        : (constList?.length ?? 0);
    final List<CodecRef> result = <CodecRef>[];
    for (int i = 0; i < count; i++) {
      final Expression? expr = i < exprElements.length ? exprElements[i] : null;
      final DartObject? constant = (constList != null && i < constList.length)
          ? constList[i]
          : null;
      result.add(
        _readCodecArg(
          constant: constant,
          expression: expr,
          className: className,
          fieldName: 'codecs[$i]',
          element: element,
        )!,
      );
    }
    return result;
  }

  AnnotationArgs? _annotationArgumentsForElement(
    Element element,
    String annotationName,
  ) {
    final AstNode? node = _reader.declarationNode(element);
    if (node == null) return null;
    return annotationArguments(node, annotationName);
  }

  ActionContract? _actionContractFromArgs(AnnotationArgs? actionArgs) {
    if (actionArgs == null) return null;
    final Object? contract = actionArgs.fields['contract'];
    if (contract is ActionContract) return contract;
    // AST: contract may be expressed as prefixed identifier etc folded differently.
    final Expression? expr = actionArgs.named('contract');
    if (expr != null) {
      final String? member = _actionContractMemberFromExpression(expr);
      return _actionContractFromName(member);
    }
    // evaluateExpression doesn't know ActionContract constants; but the named
    // expression may have been folded as null. Try from expression.
    return null;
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
    final bool bare = kA2uiBareMarkers.any(
      (A2uiMarker m) => m.markerName == annotation,
    );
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
      if (name == null ||
          !kA2uiReadMarkers.any((A2uiMarker m) => m.markerName == name)) {
        continue;
      }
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
      if (name != null &&
          kA2uiReadMarkers.any((A2uiMarker m) => m.markerName == name)) {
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
      if (marker != null && kAllA2uiMarkerNames.contains(marker.name)) {
        return true;
      }
      // The annotation class did not resolve (or resolved to something that is
      // not a class): the written spelling is all the element model has.
      final String? name = _writtenNameAt(element, i);
      if (name != null && kAllA2uiMarkerNames.contains(name)) return true;
    }
    // The annotation class resolved nowhere at all: the written spelling on the
    // parsed declaration is all the element model has (the tolerance for the app's
    // own annotation file).
    if (_spellsA2uiMarker(element)) return true;
    // The AST route: an annotation the canonical checker accepts whose constant
    // cannot be computed still spells a marker.
    for (final A2uiMarker marker in kA2uiReadMarkers) {
      if (hasAnnotationAst(element, marker.markerName)) return true;
    }
    for (final String marker in kRemovedMarkerNames) {
      if (_hasRemovedMarkerAst(element, marker)) return true;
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
      if (name != null &&
          kA2uiReadMarkers.any((A2uiMarker m) => m.markerName == name)) {
        return true;
      }
    }
    return false;
  }

  /// The declared top-level class named [name] in [library] (defaults to the
  /// props class's library) or any library it imports/exports; null when not
  /// found. Used by the classifier's `_enumClassOf` to recover an enum element
  /// when a type's element is not an [EnumElement] (an unresolved stand-in).
  InterfaceElement? declaredClass(String name, {LibraryElement? library}) {
    library ??= this.library;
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
      final String annName = meta.name.name;
      if (annName != annotation && !annName.startsWith('$annotation.')) {
        continue;
      }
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

  /// The [object] as a [ReturnAnnotation], recognized structurally by the
  /// sealed `A2uiFunctionReturn` subtype name. Null when omitted.
  ReturnAnnotation? _returnTypeFromObject(
    DartObject? object, {
    Expression? expression,
    required Element element,
    required String className,
  }) {
    if (object == null || object.isNull) return null;
    final DartType? type = object.type;
    final String? typeName = type is InterfaceType ? type.element.name : null;
    final String? variant = switch (typeName) {
      'A2uiStringReturn' => 'string',
      'A2uiNumberReturn' => 'number',
      'A2uiBooleanReturn' => 'boolean',
      'A2uiArrayReturn' => 'array',
      'A2uiAnyReturn' => 'any',
      'A2uiVoidReturn' => 'void_',
      'A2uiValidationResultReturn' => 'validationResult',
      'A2uiObjectReturn' => 'object',
      _ => null,
    };
    if (variant == null) {
      // Backward-ish tolerance: old enum form A2uiReturnType.x
      final String? member = enumMemberName(object);
      if (_typeIsNamed(object.type, 'A2uiReturnType') && member != null) {
        final A2uiReturnType? wire = A2uiReturnType.values
            .where((A2uiReturnType value) => value.name == member)
            .firstOrNull;
        if (wire != null) {
          return ReturnAnnotation(wireType: wire, variantName: wire.name);
        }
      }
      return null;
    }
    final A2uiReturnType wire = switch (variant) {
      'string' => A2uiReturnType.string,
      'number' => A2uiReturnType.number,
      'boolean' => A2uiReturnType.boolean,
      'array' => A2uiReturnType.array,
      'any' => A2uiReturnType.any,
      'void_' => A2uiReturnType.void_,
      'validationResult' => A2uiReturnType.validationResult,
      'object' => A2uiReturnType.object,
      _ => A2uiReturnType.any,
    };
    CodecRef? codec;
    if (variant == 'object' || variant == 'array') {
      final DartObject? codecObj = object.getField('codec');
      final Expression? codecExpr = _namedArgOfExpression(expression, 'codec');
      if ((codecObj != null && !codecObj.isNull) || codecExpr != null) {
        codec = _readCodecArgForReturn(
          constant: codecObj,
          expression: codecExpr,
          className: className,
          element: element,
          variant: variant,
        );
      }
    }
    return ReturnAnnotation(wireType: wire, variantName: variant, codec: codec);
  }

  /// AST fallback for reading `A2uiFunctionReturn.*()` / old enum.
  ReturnAnnotation? _returnTypeFromExpression(
    Expression? expression, {
    required Element element,
    required String className,
  }) {
    if (expression == null) return null;
    // New sealed factory form: A2uiFunctionReturn.object(codec: ...) / .string()
    final _InvocationLike? inv = _invocationLike(expression);
    if (inv != null && inv.receiverName == 'A2uiFunctionReturn') {
      final String? variant = switch (inv.memberName) {
        'string' => 'string',
        'number' => 'number',
        'boolean' => 'boolean',
        'array' => 'array',
        'any' => 'any',
        'void_' => 'void_',
        'validationResult' => 'validationResult',
        'object' => 'object',
        _ => null,
      };
      if (variant != null) {
        final A2uiReturnType wire = switch (variant) {
          'string' => A2uiReturnType.string,
          'number' => A2uiReturnType.number,
          'boolean' => A2uiReturnType.boolean,
          'array' => A2uiReturnType.array,
          'any' => A2uiReturnType.any,
          'void_' => A2uiReturnType.void_,
          'validationResult' => A2uiReturnType.validationResult,
          'object' => A2uiReturnType.object,
          _ => A2uiReturnType.any,
        };
        CodecRef? codec;
        if (variant == 'object' || variant == 'array') {
          final Expression? codecExpr = inv.named['codec'];
          final DartObject? codecConst = codecExpr == null
              ? null
              : _constantValueOfExpression(codecExpr);
          if ((codecConst != null && !codecConst.isNull) || codecExpr != null) {
            codec = _readCodecArgForReturn(
              constant: codecConst,
              expression: codecExpr,
              className: className,
              element: element,
              variant: variant,
            );
          }
        }
        return ReturnAnnotation(
          wireType: wire,
          variantName: variant,
          codec: codec,
        );
      }
    }
    // Backward-ish: old A2uiReturnType.name enum.
    final String? member =
        enumMemberFromExpression(expression, 'A2uiReturnType') ??
        _declaredEnumMember(expression, 'A2uiReturnType');
    if (member == null) return null;
    final A2uiReturnType? wire = A2uiReturnType.values
        .where((A2uiReturnType value) => value.name == member)
        .firstOrNull;
    if (wire == null) return null;
    return ReturnAnnotation(wireType: wire, variantName: wire.name);
  }

  _InvocationLike? _invocationLike(Expression? expression) {
    if (expression is MethodInvocation) {
      final Expression? target = expression.target;
      final String? receiver = target is SimpleIdentifier ? target.name : null;
      final Map<String, Expression> named = <String, Expression>{};
      _collectNamedArgs(expression.argumentList.arguments, named);
      return _InvocationLike(receiver, expression.methodName.name, named);
    }
    if (expression is InstanceCreationExpression) {
      final String typeName = expression.constructorName.type.name.lexeme;
      final String? member = expression.constructorName.name?.name;
      if (member == null) return null;
      final Map<String, Expression> named = <String, Expression>{};
      _collectNamedArgs(expression.argumentList.arguments, named);
      return _InvocationLike(typeName, member, named);
    }
    return null;
  }

  void _collectNamedArgs(
    Iterable<Object?> args,
    Map<String, Expression> named,
  ) {
    for (final Object? arg in args) {
      if (arg is NamedArgument) {
        named[arg.name.lexeme] = arg.argumentExpression;
      }
    }
  }

  Expression? _namedArgOfExpression(Expression? expression, String name) {
    final _InvocationLike? inv = _invocationLike(expression);
    return inv?.named[name];
  }

  CodecRef? _readCodecArgForReturn({
    required DartObject? constant,
    required Expression? expression,
    required String className,
    required Element element,
    required String variant,
  }) {
    final bool declared =
        (constant != null && !constant.isNull) || expression != null;
    if (!declared) return null;
    final String runtimeExpression = expression == null
        ? ''
        : _reader.verbatimSource(expression);
    if (runtimeExpression.isEmpty) {
      // Constant exists but no source expression; try to recover from constant only
      // by synthesizing nothing - can't emit. Fail clearly.
      if (constant != null && !constant.isNull) {
        // Try to derive a minimal expression from a simple identifier/constant? No.
        // Require expression.
      }
      throw InvalidGenerationSourceError(
        'The @A2uiGenFunction on "$className" declares '
        'returnType.$variant(codec: ...), '
        'but the codec expression could not be read. Provide a const A2uiCodec '
        'expression that resolves at the top level of the host library.',
        element: element,
      );
    }
    _checkTopLevelCodecExpression(
      expression!,
      className: className,
      fieldName: 'returnType',
      element: element,
    );
    DartObject? effective = constant;
    if (effective == null || effective.isNull) {
      effective = _constantValueOfExpression(expression);
    }
    if (effective == null || effective.isNull) {
      throw InvalidGenerationSourceError(
        'The @A2uiGenFunction on "$className" declares '
        'returnType.$variant(codec: '
        '$runtimeExpression), but the codec is not a const value the generator '
        'can evaluate. Make the codec a const expression (a top-level const or '
        'a const constructor invocation) that resolves at the top level of the '
        'host library.',
        element: element,
      );
    }
    return _codecRefFromConstant(
      effective,
      runtimeExpression: runtimeExpression,
      expression: expression,
      className: className,
      fieldName: 'returnType',
      element: element,
    );
  }

  /// The [object] as an [AllowedCallers], recognized structurally the way
  /// [_returnTypeFromObject] recognizes the return type. Null when the annotation
  /// omits the argument (callers omit-by-default).
  AllowedCallers? _allowedCallersFromObject(DartObject? object) {
    return allowedCallersFromObject(object);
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

  FunctionSpec? _functionSpecFromFieldElement(
    FieldElement field, {
    String? fieldName,
    int depth = 0,
  }) {
    if (depth > 6) return null;
    // 1) Constant value (works when the analyzer can fold it).
    final DartObject? fieldValue = field.computeConstantValue();
    final FunctionSpec? folded = functionSpecFromObject(
      fieldValue,
      fieldName: fieldName,
    );
    if (folded != null) return folded;

    // 2) Constant value unavailable (cross-library/part-file fold limitation):
    // fall back to the field's AST initializer.
    final AstNode? node = _reader.declarationNode(field);
    if (node is! VariableDeclaration) return null;
    final Expression? initializer = node.initializer;
    if (initializer == null) return null;

    // Direct `const FunctionSpec('name', <...>{...})` construction.
    final FunctionSpec? fromCtor = _functionSpecFromConstructorAst(
      initializer,
      fieldName: fieldName,
    );
    if (fromCtor != null) return fromCtor;

    // Alias reference (`= Other.spec` / `= $Base.spec` / `= prefix.Base.spec`):
    // resolve recursively, preferring the field's own library for name lookup.
    final FunctionSpec? aliased = _functionSpecFromExpression(
      initializer,
      fieldName: fieldName,
      depth: depth + 1,
      contextLibrary: field.library,
    );
    if (aliased != null) return aliased;

    // Fallback for part-file classes not found by getClass(): resolve the
    // target class name from the enclosing class's type hierarchy.
    final ({String? className, String memberName})? parts = _classMemberParts(
      initializer,
    );
    final Element enclosing = field.enclosingElement;
    if (enclosing is InterfaceElement) {
      final List<InterfaceType> types = <InterfaceType>[
        enclosing.thisType,
        ...enclosing.allSupertypes,
      ];
      if (parts != null && parts.className != null) {
        for (final InterfaceType type in types) {
          if (type.element.name != parts.className) continue;
          final FieldElement? target = staticFieldNamed(
            type.element,
            parts.memberName,
          );
          if (target == null) continue;
          final FunctionSpec? foldedTarget = _functionSpecFromFieldElement(
            target,
            fieldName: fieldName,
            depth: depth + 1,
          );
          if (foldedTarget != null) return foldedTarget;
        }
      }
      // Last resort: same member name on any supertype (covers unresolved
      // alias class name in part-file contexts).
      if (parts != null) {
        for (final InterfaceType type in types) {
          final FieldElement? target = staticFieldNamed(
            type.element,
            parts.memberName,
          );
          if (target == null || target == field) continue;
          final FunctionSpec? foldedTarget = _functionSpecFromFieldElement(
            target,
            fieldName: fieldName,
            depth: depth + 1,
          );
          if (foldedTarget != null) return foldedTarget;
        }
      }
    }
    if (field.name == 'spec' && enclosing is InterfaceElement) {
      return _functionSpecFromFunctionClass(enclosing);
    }

    return null;
  }

  FunctionSpec? _functionSpecFromConstructorAst(
    Expression expression, {
    String? fieldName,
  }) {
    final ArgumentList? argumentList;
    final String? typeName;
    if (expression is InstanceCreationExpression) {
      argumentList = expression.argumentList;
      typeName = expression.constructorName.type.name.lexeme;
    } else if (expression is MethodInvocation && expression.target == null) {
      // Unresolved AST may represent a const constructor as MethodInvocation.
      argumentList = expression.argumentList;
      typeName = expression.methodName.name;
    } else {
      return null;
    }
    if (typeName != 'FunctionSpec') return null;
    final List<Expression> positional = <Expression>[];
    AllowedCallers? allowedCallers;
    for (final Argument argument in argumentList.arguments) {
      if (argument case final NamedArgument named) {
        if (named.name.lexeme == 'allowedCallers') {
          allowedCallers = _allowedCallersFromExpression(
            named.argumentExpression,
          );
        }
      } else {
        positional.add(argument.argumentExpression);
      }
    }
    if (positional.length < 2) return null;
    final Object? nameValue = evaluateExpression(positional[0]);
    final Object? schemaValue = evaluateExpression(positional[1]);
    if (nameValue is! String || schemaValue is! Map) return null;
    final Map<String, Object?> argumentSchemaMap = <String, Object?>{
      for (final MapEntry<Object?, Object?> entry in schemaValue.entries)
        '${entry.key}': entry.value,
    };
    return FunctionSpec(
      nameValue,
      argumentSchemaMap,
      allowedCallers: allowedCallers,
    );
  }

  /// Last-resort: scan parsed library units (including parts) for a class and a
  /// static field, then fold the initializer from AST. This covers part-file
  /// classes that `getClass()` does not expose in some build_runner contexts.
  FunctionSpec? _functionSpecFromParsedLibrary(
    LibraryElement? lib,
    String className,
    String memberName, {
    String? fieldName,
    int depth = 0,
  }) {
    if (lib == null || depth > 6) return null;
    try {
      final SomeParsedLibraryResult result = lib.session
          .getParsedLibraryByElement(lib);
      if (result is! ParsedLibraryResult) {
        return null;
      }

      for (final ParsedUnitResult unit in result.units) {
        for (final Declaration decl in unit.unit.declarations) {
          if (decl is! ClassDeclaration) continue;
          final String name = decl.namePart.typeName.lexeme;
          if (name != className) continue;
          final NodeList<ClassMember> members = decl.body.members;
          for (final ClassMember member in members) {
            if (member is! FieldDeclaration) continue;
            if (!member.isStatic) continue;
            for (final VariableDeclaration v in member.fields.variables) {
              final String vName = v.name.lexeme;
              if (vName != memberName) continue;
              final Expression? initializer = v.initializer;
              if (initializer == null) continue;
              final FunctionSpec? fromCtor = _functionSpecFromConstructorAst(
                initializer,
                fieldName: fieldName,
              );
              if (fromCtor != null) return fromCtor;
              final FunctionSpec? aliased = _functionSpecFromExpression(
                initializer,
                fieldName: fieldName,
                depth: depth + 1,
                contextLibrary: lib,
              );
              if (aliased != null) return aliased;
            }
          }
        }
      }
      // Also scan part files referenced by the defining unit (build_runner may
      // not include them in result.units).
      for (final ParsedUnitResult unit in result.units) {
        for (final Directive d in unit.unit.directives) {
          if (d is! PartDirective) continue;
          final String? uri = d.uri.stringValue;
          if (uri == null) continue;
          try {
            final Uri libUri = lib.firstFragment.source.uri;
            final Uri partUri = libUri.resolve(uri);
            final String? partPath = lib.session.uriConverter.uriToPath(
              partUri,
            );
            if (partPath == null) {
              continue;
            }
            final SomeParsedUnitResult partResult = lib.session.getParsedUnit(
              partPath,
            );
            if (partResult is! ParsedUnitResult) {
              continue;
            }
            for (final Declaration decl in partResult.unit.declarations) {
              if (decl is! ClassDeclaration) continue;
              final String name = decl.namePart.typeName.lexeme;
              if (name != className) continue;
              final NodeList<ClassMember> members = decl.body.members;
              for (final ClassMember member in members) {
                if (member is! FieldDeclaration) continue;
                if (!member.isStatic) continue;
                for (final VariableDeclaration v in member.fields.variables) {
                  final String vName = v.name.lexeme;
                  if (vName != memberName) continue;
                  final Expression? initializer = v.initializer;
                  if (initializer == null) continue;
                  final FunctionSpec? fromCtor =
                      _functionSpecFromConstructorAst(
                        initializer,
                        fieldName: fieldName,
                      );
                  if (fromCtor != null) return fromCtor;
                  final FunctionSpec? aliased = _functionSpecFromExpression(
                    initializer,
                    fieldName: fieldName,
                    depth: depth + 1,
                    contextLibrary: lib,
                  );
                  if (aliased != null) return aliased;
                }
              }
            }
          } catch (_) {
            // Best-effort fallback: ignore part parse errors.
          }
        }
      }
      // Fallback: scan sibling generated part files by convention.
      try {
        final Uri libUri = lib.firstFragment.source.uri;
        final String base = libUri.pathSegments.last.replaceAll('.dart', '');
        for (final String suffix in <String>[
          '.a2ui.g.dart',
          '.g.dart',
          '.freezed.dart',
        ]) {
          final Uri partUri = libUri.resolve('$base$suffix');
          final String? partPath = lib.session.uriConverter.uriToPath(partUri);
          if (partPath == null) continue;
          final file = File(partPath);
          if (!file.existsSync()) continue;
          final SomeParsedUnitResult partResult = lib.session.getParsedUnit(
            partPath,
          );
          if (partResult is! ParsedUnitResult) {
            continue;
          }
          for (final Declaration decl in partResult.unit.declarations) {
            if (decl is! ClassDeclaration) continue;
            final String name = decl.namePart.typeName.lexeme;
            if (name != className) continue;
            final NodeList<ClassMember> members = decl.body.members;
            for (final ClassMember member in members) {
              if (member is! FieldDeclaration) continue;
              if (!member.isStatic) continue;
              for (final VariableDeclaration v in member.fields.variables) {
                final String vName = v.name.lexeme;
                if (vName != memberName) continue;
                final Expression? initializer = v.initializer;
                if (initializer == null) continue;
                final FunctionSpec? fromCtor = _functionSpecFromConstructorAst(
                  initializer,
                  fieldName: fieldName,
                );
                if (fromCtor != null) return fromCtor;
                final FunctionSpec? aliased = _functionSpecFromExpression(
                  initializer,
                  fieldName: fieldName,
                  depth: depth + 1,
                  contextLibrary: lib,
                );
                if (aliased != null) return aliased;
              }
            }
          }
        }
      } catch (_) {}
      // Nuclear fallback: scan common source dirs for the class in .dart files.
      try {
        final List<String> dirPaths = <String>['lib', 'lib/ui', 'lib/src'];
        final Uri libUri = lib.firstFragment.source.uri;
        {
          try {
            final String? libPath = lib.session.uriConverter.uriToPath(libUri);
            if (libPath != null) {
              final File libFile = File(libPath);
              final Directory parent = libFile.parent;
              dirPaths.add(parent.path);
              dirPaths.add(parent.parent.path);
              // Also scan sibling/child dirs of the library's directory.
              if (parent.existsSync()) {
                for (final entity in parent.listSync()) {
                  if (entity is Directory) {
                    dirPaths.add(entity.path);
                  }
                }
              }
            }
          } catch (_) {}
          // As a last resort for file:// URIs, try the URI path directly.
          if (libUri.isScheme('file')) {
            try {
              final File libFile = File.fromUri(libUri);
              final Directory parent = libFile.parent;
              dirPaths.add(parent.path);
            } catch (_) {}
          }
        }
        final Set<String> seenDirs = <String>{};
        for (final String dirPath in dirPaths) {
          if (!seenDirs.add(dirPath)) continue;
          final dir = Directory(dirPath);
          if (!dir.existsSync()) continue;
          for (final entity in dir.listSync(recursive: true)) {
            if (entity is! File || !entity.path.endsWith('.dart')) continue;
            final String content = entity.readAsStringSync();
            if (!content.contains('class $className')) continue;
            final result2 = parseString(content: content);
            for (final Declaration decl in result2.unit.declarations) {
              if (decl is! ClassDeclaration) continue;
              final String name = decl.namePart.typeName.lexeme;
              if (name != className) continue;
              final NodeList<ClassMember> members = decl.body.members;
              for (final ClassMember member in members) {
                if (member is! FieldDeclaration) continue;
                if (!member.isStatic) continue;
                for (final VariableDeclaration v in member.fields.variables) {
                  final String vName = v.name.lexeme;
                  if (vName != memberName) continue;
                  final Expression? initializer = v.initializer;
                  if (initializer == null) continue;
                  final FunctionSpec? fromCtor =
                      _functionSpecFromConstructorAst(
                        initializer,
                        fieldName: fieldName,
                      );
                  if (fromCtor != null) return fromCtor;
                  final FunctionSpec? aliased = _functionSpecFromExpression(
                    initializer,
                    fieldName: fieldName,
                    depth: depth + 1,
                    contextLibrary: lib,
                  );
                  if (aliased != null) return aliased;
                }
              }
            }
          }
        }
      } catch (_) {
        // Best-effort fallback: ignore scan errors.
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  FunctionSpec? _functionSpecFromExpression(
    Expression expression, {
    String? fieldName,
    int depth = 0,
    LibraryElement? contextLibrary,
  }) {
    if (depth > 6) return null;

    // 1) Element-resolved constant value (covers direct/resolved aliases).
    final DartObject? value = _constValueOfExpression(expression);
    final FunctionSpec? folded = functionSpecFromObject(
      value,
      fieldName: fieldName,
    );
    if (folded != null) return folded;

    // 1b) Direct field element from the resolved identifier (e.g. X.spec).
    final FieldElement? directField = _fieldElementFromExpression(expression);
    if (directField != null) {
      final FunctionSpec? foldedFromField = _functionSpecFromFieldElement(
        directField,
        fieldName: fieldName,
        depth: depth + 1,
      );
      if (foldedFromField != null) return foldedFromField;
      final Element enclosing = directField.enclosingElement;
      final String? directName = directField.name;
      if (enclosing is InterfaceElement && directName != null) {
        for (final InterfaceType supertype in enclosing.allSupertypes) {
          final FieldElement? superField = staticFieldNamed(
            supertype.element,
            directName,
          );
          if (superField == null) continue;
          final FunctionSpec? foldedSuper = _functionSpecFromFieldElement(
            superField,
            fieldName: fieldName,
            depth: depth + 1,
          );
          if (foldedSuper != null) return foldedSuper;
        }
      }
    }

    // 2) SimpleIdentifier resolving to a local/top-level const (or a field).
    if (expression is SimpleIdentifier) {
      final Element? element = expression.element;
      if (element is PropertyAccessorElement) {
        final Element? variable = _accessorVariable(element);
        if (variable is VariableElement) {
          final DartObject? v = variable.computeConstantValue();
          final FunctionSpec? foldedVar = functionSpecFromObject(
            v,
            fieldName: fieldName,
          );
          if (foldedVar != null) return foldedVar;
          if (variable is FieldElement) {
            return _functionSpecFromFieldElement(
              variable,
              fieldName: fieldName,
              depth: depth + 1,
            );
          }
          // Top-level/local const: try its AST initializer.
          final AstNode? node = _reader.declarationNode(variable);
          if (node is VariableDeclaration && node.initializer != null) {
            final Expression initializer = node.initializer!;
            final FunctionSpec? fromCtor = _functionSpecFromConstructorAst(
              initializer,
              fieldName: fieldName,
            );
            if (fromCtor != null) return fromCtor;
            return _functionSpecFromExpression(
              initializer,
              fieldName: fieldName,
              depth: depth + 1,
              contextLibrary: variable.library,
            );
          }
        }
      } else if (element is VariableElement) {
        final DartObject? v = element.computeConstantValue();
        final FunctionSpec? foldedVar = functionSpecFromObject(
          v,
          fieldName: fieldName,
        );
        if (foldedVar != null) return foldedVar;
        final AstNode? node = _reader.declarationNode(element);
        if (node is VariableDeclaration && node.initializer != null) {
          final Expression initializer = node.initializer!;
          final FunctionSpec? fromCtor = _functionSpecFromConstructorAst(
            initializer,
            fieldName: fieldName,
          );
          if (fromCtor != null) return fromCtor;
          return _functionSpecFromExpression(
            initializer,
            fieldName: fieldName,
            depth: depth + 1,
            contextLibrary: element.library,
          );
        }
      }
    }

    // 3) Name-based lookup for `X.spec` / `prefix.X.spec` (unresolved element).
    final ({String? className, String memberName})? parts = _classMemberParts(
      expression,
    );
    if (parts == null) return null;
    final String? className = parts.className;
    final String memberName = parts.memberName;
    if (className == null) return null;

    // Resolve the target class element X: prefer the expression's resolved
    // element, then name lookup in the context library, then current library.
    InterfaceElement? klass = _classElementFromExpression(expression);
    final LibraryElement? lookupLibrary = contextLibrary ?? library;
    klass ??= declaredClass(className, library: lookupLibrary);
    if (klass == null && contextLibrary != null && contextLibrary != library) {
      klass = declaredClass(className);
    }
    if (klass == null) {
      return _functionSpecFromParsedLibrary(
            lookupLibrary,
            className,
            memberName,
            fieldName: fieldName,
            depth: depth,
          ) ??
          (lookupLibrary != library
              ? _functionSpecFromParsedLibrary(
                  library,
                  className,
                  memberName,
                  fieldName: fieldName,
                  depth: depth,
                )
              : null);
    }

    final FieldElement? field = staticFieldNamed(klass, memberName);
    if (field != null) {
      final FunctionSpec? foldedFromField = _functionSpecFromFieldElement(
        field,
        fieldName: fieldName,
        depth: depth + 1,
      );
      if (foldedFromField != null) return foldedFromField;
    }

    // Alias-to-base fallback: a `static const FunctionSpec spec = $Base.spec;`
    // re-export may not yield a computable constant value in this context (the
    // same cross-library/part-file constant-fold limitation that triggers the AST
    // fallback). The direct `FunctionSpec(...)` construction lives on the
    // generated `$`-base superclass; try the same static field up the supertypes.
    for (final InterfaceType supertype in klass.allSupertypes) {
      final FieldElement? superField = staticFieldNamed(
        supertype.element,
        memberName,
      );
      if (superField == null) continue;
      final FunctionSpec? foldedSuper = _functionSpecFromFieldElement(
        superField,
        fieldName: fieldName,
        depth: depth + 1,
      );
      if (foldedSuper != null) return foldedSuper;
    }
    // Last resort: scan parsed library units for the class (handles part-file
    // classes not exposed by getClass() and unresolved supertypes).
    return _functionSpecFromParsedLibrary(
      contextLibrary ?? library,
      className,
      memberName,
      fieldName: fieldName,
      depth: depth,
    );
  }

  /// Folds a `contract:` expression on the declaration-AST route.
  CallContract? _callContractFromExpression(
    Expression? expression, {
    String? fieldName,
  }) {
    if (expression == null) return null;
    final DartObject? value = _constValueOfExpression(expression);
    final CallContract? folded = callContractFromObject(
      value,
      fieldName: fieldName,
    );
    if (folded != null) return folded;

    final String? member = _enumMemberNameLoose(expression, 'CallContract');
    if (member != null) {
      final CallContract? byName = switch (member) {
        'callOnly' => CallContract.callOnly,
        'literalOrCall' => CallContract.literalOrCall,
        'dynamicValue' => CallContract.dynamicValue,
        'literalOnly' => CallContract.literalOnly,
        _ => null,
      };
      if (byName != null) return byName;
    }
    final String where = fieldName == null ? '' : ' on field "$fieldName"';
    throw InvalidGenerationSourceError(
      '@A2uiGenProp$where declares contract: but the value is not a '
      'CallContract the reader can fold.',
    );
  }

  /// Best-effort constant value for an identifier/property expression.
  DartObject? _constValueOfExpression(Expression expression) {
    Element? element = switch (expression) {
      final PrefixedIdentifier id => id.identifier.element,
      final PropertyAccess access => access.propertyName.element,
      final SimpleIdentifier id => id.element,
      _ => null,
    };
    if (element is PropertyAccessorElement) {
      element = _accessorVariable(element);
    }
    if (element is VariableElement) {
      return element.computeConstantValue();
    }
    return null;
  }

  /// The backing variable of a property accessor.
  Element? _accessorVariable(PropertyAccessorElement element) {
    return element.variable;
  }

  /// Resolves the static field referenced by `X.spec` / `prefix.X.spec` / `spec`
  /// from the element model when available.
  FieldElement? _fieldElementFromExpression(Expression expression) {
    final Element? element = switch (expression) {
      final PrefixedIdentifier id => id.identifier.element,
      final PropertyAccess access => access.propertyName.element,
      final SimpleIdentifier id => id.element,
      _ => null,
    };
    if (element is PropertyAccessorElement) {
      final Element? variable = _accessorVariable(element);
      if (variable is FieldElement) return variable;
    }
    if (element is FieldElement) return element;
    return null;
  }

  /// Resolves the target class element of a `X.spec` / `prefix.X.spec` expression
  /// from the element model when available.
  InterfaceElement? _classElementFromExpression(Expression expression) {
    if (expression is PrefixedIdentifier) {
      // `X.spec` where prefix X may be a class element.
      final Element? prefixElement = expression.prefix.element;
      if (prefixElement is InterfaceElement) return prefixElement;
      // If prefix is an import prefix, identifier might be the class.
      final Element? idElement = expression.identifier.element;
      if (idElement is PropertyAccessorElement) {
        final Element enclosing = idElement.enclosingElement;
        if (enclosing is InterfaceElement) return enclosing;
      } else if (idElement is FieldElement) {
        final Element enclosing = idElement.enclosingElement;
        if (enclosing is InterfaceElement) return enclosing;
      }
      return null;
    }
    if (expression is PropertyAccess) {
      final Expression? target = expression.target;
      if (target is SimpleIdentifier) {
        final Element? element = target.element;
        if (element is InterfaceElement) return element;
      } else if (target is PrefixedIdentifier) {
        // `prefix.Class.member` — identifier is the class.
        final Element? element = target.identifier.element;
        if (element is InterfaceElement) return element;
        // Or prefix is class (less common here).
        final Element? prefixElement = target.prefix.element;
        if (prefixElement is InterfaceElement) return prefixElement;
      } else if (target is PropertyAccess) {
        // Nested access: try resolving the target's property as a class.
        final Element? element = target.propertyName.element;
        if (element is InterfaceElement) return element;
      }
      // Also try the propertyName's enclosing element.
      final Element? propElement = expression.propertyName.element;
      if (propElement is PropertyAccessorElement) {
        final Element enclosing = propElement.enclosingElement;
        if (enclosing is InterfaceElement) return enclosing;
      } else if (propElement is FieldElement) {
        final Element enclosing = propElement.enclosingElement;
        if (enclosing is InterfaceElement) return enclosing;
      }
      return null;
    }
    return null;
  }

  /// Extracts `<ClassName>.<member>` from simple prefixed/property expressions.
  ({String? className, String memberName})? _classMemberParts(
    Expression expression,
  ) {
    if (expression case final PrefixedIdentifier id) {
      return (className: id.prefix.name, memberName: id.identifier.name);
    }
    if (expression case final PropertyAccess access) {
      final Expression? target = access.target;
      if (target is SimpleIdentifier) {
        return (className: target.name, memberName: access.propertyName.name);
      }
      if (target is PrefixedIdentifier) {
        // `prefix.Class.member` — use the class identifier name.
        return (
          className: target.identifier.name,
          memberName: access.propertyName.name,
        );
      }
    }
    return null;
  }

  /// Name-only enum member extraction for unresolved AST expressions.
  String? _enumMemberNameLoose(Expression expression, String enumName) {
    if (expression case final PrefixedIdentifier id) {
      if (id.prefix.name == enumName) return id.identifier.name;
    }
    if (expression case final PropertyAccess access) {
      final Expression? target = access.target;
      if (target is SimpleIdentifier && target.name == enumName) {
        return access.propertyName.name;
      }
    }
    // Resolved-element path.
    final String? resolved = enumMemberFromExpression(expression, enumName);
    return resolved;
  }
}

class _InvocationLike {
  const _InvocationLike(this.receiverName, this.memberName, this.named);
  final String? receiverName;
  final String memberName;
  final Map<String, Expression> named;
}
