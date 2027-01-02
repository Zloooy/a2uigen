/// Consistency validation for the props pipeline: the child-vs-
/// `allowedChildren` check, the `@A2uiGenComponent` class's static `build` method
/// checks, and the `@A2uiGenFunction` class's static `call` method checks. Every
/// failure throws [InvalidGenerationSourceError] naming the offending
/// class/field/type; the error texts are pinned by the package's tests and must
/// not be reworded.
library;

import 'package:a2ui_core/a2ui_core.dart' show A2uiReturnType;
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:source_gen/source_gen.dart';

import 'annotation_checkers.dart' show a2uiNodeClassName;
import 'codec_registry.dart' show CodecRegistry;
import 'element_reader.dart';
import 'props_model.dart'
    show PropFieldEntry, PropFieldKind, PropsModel, ReturnAnnotation, CodecRef;
import 'sdk_contract.dart' show dataContextNames, validationResultName;

/// Validates the hand-written implementation class's business-logic method
/// (`build` / `call`) against what the resolved model asks of it.
class PropValidator {
  /// Creates a validator.
  PropValidator([ElementReader? reader]) : _reader = reader ?? ElementReader();

  /// The fixed business-logic method name a `@A2uiGenComponent` class declares.
  static const String buildMethodName = 'build';

  /// The fixed business-logic method name a `@A2uiGenFunction` class declares.
  static const String callMethodName = 'call';

  /// Parses annotated declarations for the superclass-name fallback (the
  /// declared superclass may be an error type, recovered from the AST).
  final ElementReader _reader;

  /// The names recognized for the `@A2uiGenFunction` body's second positional
  /// parameter: the `a2ui_core` context type, matched by *declared name*.
  static const Set<String> _dataContextNames = dataContextNames;

  /// Child/children conflicts. Each conflict throws [InvalidGenerationSourceError]
  /// naming the component and both keys.
  void checkChildConsistency(
    InterfaceElement propsClass,
    String propsName,
    List<PropFieldEntry> fields,
    List<String>? allowedChildren, {
    bool allowAnyChild = false,
    String? componentClassName,
  }) {
    final String component = componentClassName ?? propsName;
    PropFieldEntry? childField;
    for (final PropFieldEntry field in fields) {
      if (field.kind == PropFieldKind.child ||
          field.kind == PropFieldKind.childList) {
        childField = field;
        break;
      }
    }

    // allowAnyChild true AND allowedChildren is not null (either [] or non-empty).
    if (allowAnyChild && allowedChildren != null) {
      throw InvalidGenerationSourceError(
        'The @A2uiGenComponent "$component" declares allowAnyChild: true but also '
        'declares allowedChildren: these options are mutually exclusive (name '
        'both allowAnyChild and allowedChildren).',
        element: propsClass,
      );
    }

    // allowAnyChild true AND a child/childList prop exists.
    if (allowAnyChild && childField != null) {
      throw InvalidGenerationSourceError(
        'The @A2uiGenComponent "$component" declares allowAnyChild: true but also '
        'declares a ${childField.kind == PropFieldKind.child ? 'child' : 'child-list'} '
        'prop "${childField.name}": these options are mutually exclusive (name '
        'both allowAnyChild and the child property).',
        element: propsClass,
      );
    }

    // allowedChildren is [] AND a child/childList prop exists (keep existing).
    if (allowedChildren == null || allowedChildren.isNotEmpty) return;
    if (childField == null) return;
    throw InvalidGenerationSourceError(
      'Field "${childField.name}" of @A2uiGenProps class "$propsName" is a '
      '${childField.kind == PropFieldKind.child ? 'child' : 'child-list'} '
      'property, but the component declares an empty allowedChildren: it '
      'may not contain any child, so the props record must not carry one.',
      element: propsClass,
    );
  }

  /// The static business-logic method named [methodName] on the annotated class
  /// [klass]; throws naming the class when it declares no such method, or
  /// declares it as an instance method. Only the class's own declarations count:
  /// an inherited method belongs to the generated base.
  MethodElement businessMethod(InterfaceElement klass, String methodName) {
    for (final MethodElement method in klass.methods) {
      if (method.name != methodName) continue;
      if (!method.isStatic) {
        throw InvalidGenerationSourceError(
          'The @A2ui${methodName == callMethodName ? 'Function' : 'Component'} '
          'class "${klass.name}" must declare its $methodName method as '
          'static: the generated base forwards ${klass.name}.$methodName(...) '
          'without an instance.',
          element: klass,
        );
      }
      return method;
    }
    throw InvalidGenerationSourceError(
      'The @A2ui${methodName == callMethodName ? 'Function' : 'Component'} '
      'class "${klass.name}" declares no static $methodName method: the '
      'implementation class carries its business logic as a static '
      '$methodName method the generated base forwards.',
      element: klass,
    );
  }

  /// The class must `extend` the generated `$`-base whose name follows the
  /// convention (`$<ClassName>Component` / `$<ClassName>Function`). The class may
  /// extend either that name or its own name prefixed with `$`.
  void checkSuperBaseName(
    InterfaceElement klass,
    String className,
    String baseName,
  ) {
    final String? declared = declaredSuperName(klass);
    if (declared == baseName) return;
    final String conventional = _conventionalBaseName(className);
    if (declared == conventional) return;
    throw InvalidGenerationSourceError(
      'The class "$className" must extend the generated base "$baseName": '
      'its declared superclass is "${declared ?? 'none'}".',
      element: klass,
    );
  }

  /// The generated base's conventional name for [className]: the class name with
  /// a single trailing `Component` / `Function` removed and a `$` prepended.
  static String _conventionalBaseName(String className) {
    for (final String suffix in const <String>['Component', 'Function']) {
      if (className.endsWith(suffix) && className.length > suffix.length) {
        return '\$${className.substring(0, className.length - suffix.length)}';
      }
    }
    return '\$$className';
  }

  /// The declared superclass's name for [klass]: the element model's supertype
  /// name when it resolves, the written `extends` lexeme from the AST when the
  /// type is an error type, and null when the class declares no superclass.
  String? declaredSuperName(InterfaceElement klass) {
    final InterfaceType? superclass = klass.supertype;
    if (superclass != null && superclass.element.name != 'Object') {
      return superclass.element.name;
    }
    final AstNode? node = _reader.declarationNode(klass);
    if (node is ClassDeclaration) {
      final TypeAnnotation? type = node.extendsClause?.superclass;
      if (type is NamedType) return type.name.lexeme;
    }
    return superclass?.element.name;
  }

  /// Checks the static `build` method's shape: three positional parameters when
  /// the component cannot have children, four when it can.
  void validateBuilderSignature(MethodElement builder, PropsModel model) {
    final FunctionType type = builder.type;
    final int expected = model.takesBuildChild ? 4 : 3;
    final List<DartType> positional = type.normalParameterTypes;
    if (positional.length != expected) {
      final String className = builder.enclosingElement?.name ?? '';
      if (model.takesBuildChild) {
        throw InvalidGenerationSourceError(
          'The @A2uiGenComponent builder "$className.$buildMethodName" must '
          'take exactly '
          'four positional parameters: (BuildContext, A2uiGenNode, '
          '<Props>, ChildWidgetBuilder).',
          element: builder,
        );
      }
      final bool explicitEmptyAllowedChildren =
          model.allowedChildren != null && model.allowedChildren!.isEmpty;
      final String reason = explicitEmptyAllowedChildren
          ? 'The "${model.componentName}" model has no child '
                'property and declares an empty allowedChildren, so the '
                'component cannot have children and its builder takes no '
                'ChildWidgetBuilder.'
          : 'The "${model.componentName}" model has no child '
                'property and omitted allowedChildren, so the '
                'component cannot have children and its builder takes no '
                'ChildWidgetBuilder.';
      throw InvalidGenerationSourceError(
        'The @A2uiGenComponent builder "$className.$buildMethodName" must '
        'take exactly '
        'three positional parameters: (BuildContext, A2uiGenNode, '
        '<Props>). $reason',
        element: builder,
      );
    }
    final DartType nodeType = positional[1];
    final InterfaceElement? nodeElement = nodeType is InterfaceType
        ? nodeType.element
        : null;
    if (nodeElement == null || nodeElement.name != a2uiNodeClassName) {
      final String className = builder.enclosingElement?.name ?? '';
      throw InvalidGenerationSourceError(
        'The @A2uiGenComponent builder "$className.$buildMethodName" must take '
        'the `A2uiGenNode` class as its second positional parameter, but it takes '
        '"${nodeType.getDisplayString()}".',
        element: builder,
      );
    }
  }

  /// Checks the static `call` method's shape against the args class: exactly two
  /// positional parameters, param 0's declared interface type is [argsClass],
  /// param 1 is named `DataContext` by declared type name, and the return type is
  /// leniently assignable to [returnType] (or [inferReturnType]'s inference when
  /// the annotation omits `returnType:`).
  void validateFunctionSignature(
    MethodElement body,
    InterfaceElement argsClass,
    A2uiReturnType? returnType,
  ) {
    final String className = body.enclosingElement?.name ?? '';
    final FunctionType type = body.type;
    final List<DartType> positional = type.normalParameterTypes;
    if (positional.length != 2 ||
        type.optionalParameterTypes.isNotEmpty ||
        type.formalParameters.any((FormalParameterElement p) => p.isNamed)) {
      throw InvalidGenerationSourceError(
        'The @A2uiGenFunction body "$className.$callMethodName" must take exactly '
        'two positional '
        'parameters: (<ArgsClass>, DataContext).',
        element: body,
      );
    }

    // Param 0: the args class, by *declared interface type*.
    final DartType argsParameter = positional.first;
    final InterfaceElement? argsOfBody = argsParameter is InterfaceType
        ? argsParameter.element
        : null;
    if (argsOfBody == null || !identical(argsOfBody, argsClass)) {
      throw InvalidGenerationSourceError(
        'The @A2uiGenFunction body "$className.$callMethodName" must take the '
        '@A2uiGenProps args '
        'class "${argsClass.name}" as its first positional parameter; its '
        'first parameter is "$argsParameter".',
        element: body,
      );
    }

    // Param 1: the DataContext, recognized by *declared type name*.
    final DartType contextParameter = positional[1];
    if (!_isNamedRef(contextParameter, _dataContextNames)) {
      throw InvalidGenerationSourceError(
        'The @A2uiGenFunction body "$className.$callMethodName" must take the '
        'A2UI DataContext as '
        'its second positional parameter; its second parameter is '
        '"$contextParameter", not DataContext.',
        element: body,
      );
    }

    validateFunctionReturn(
      body,
      className,
      type.returnType,
      returnType == null
          ? null
          : ReturnAnnotation(
              wireType: returnType,
              variantName: returnType.name,
            ),
    );
  }

  /// Validates a function return contract against the declared sealed return
  /// annotation (or inferred contract when [declared] is null).
  void validateFunctionReturn(
    MethodElement body,
    String className,
    DartType returned,
    ReturnAnnotation? declared, {
    CodecRef? resolvedReturnCodec,
  }) {
    final A2uiReturnType wire = declared?.wireType ?? inferReturnType(returned);

    // Codec is only meaningful for object and array returns.
    if (declared != null &&
        !declared.isObject &&
        !declared.isArray &&
        declared.codec != null) {
      throw InvalidGenerationSourceError(
        'The @A2uiGenFunction "$className" declares returnType '
        '${declared.variantName} with a codec, but codecs are only supported '
        'for object() and array() returns.',
        element: body,
      );
    }

    if (declared == null) {
      // Inferred: keep existing family behavior, but unknown non-map object
      // types require an explicit codec or JSON-map/any escape hatch.
      if (wire == A2uiReturnType.object) {
        if (_isJsonNativeMap(returned)) return;
        if (returned is VoidType) return;
        if (resolvedReturnCodec != null) {
          _validateReturnCodecType(
            body,
            className,
            returned,
            resolvedReturnCodec,
          );
          return;
        }
        // Bare Object/dynamic remain permissive for backward compat.
        final String dn = returned.getDisplayString();
        if (dn == 'dynamic' || dn == 'Object' || dn == 'Object?') return;
        // Unknown non-map interface type requires explicit codec/map/any.
        throw InvalidGenerationSourceError(
          'The @A2uiGenFunction "$className.${PropValidator.callMethodName}" returns '
          '"$returned", which cannot be auto-serialized as an object return. '
          'Declare `returnType: A2uiFunctionReturn.object(codec: <codec>)`, '
          'register/resolve a matching codec, return a JSON-native '
          '`Map<String, Object?>`, or use `A2uiFunctionReturn.any()`.',
          element: body,
        );
      }
      return;
    }

    if (declared.isAny) return;

    if (declared.isVoid) {
      if (returned is! VoidType) {
        throw InvalidGenerationSourceError(
          'The @A2uiGenFunction body "$className.$callMethodName" returns '
          '"$returned", which is not assignable to the declared returnType "void_".',
          element: body,
        );
      }
      return;
    }

    if (declared.isObject) {
      final CodecRef? codec = resolvedReturnCodec ?? declared.codec;
      if (codec != null) {
        _validateReturnCodecType(
          body,
          className,
          returned,
          codec,
          variant: 'object',
        );
        return;
      }
      // object() without codec: only JSON-native map.
      if (_isJsonNativeMap(returned)) return;
      throw InvalidGenerationSourceError(
        'The @A2uiGenFunction body "$className.$callMethodName" returns '
        '"$returned", but returnType object() without a codec only allows a '
        'JSON-native Map return (for example Map<String, Object?>). '
        'Use `A2uiFunctionReturn.object(codec: <codec>)` for typed DTOs, '
        'return a JSON map, or use `A2uiFunctionReturn.any()`.',
        element: body,
      );
    }

    if (declared.isArray) {
      final CodecRef? codec = resolvedReturnCodec ?? declared.codec;
      if (codec != null) {
        // The array codec is an ITEM codec: the codec's T must be the element
        // type of the returned List (the D10 element-codec convention), not the
        // whole list type.
        _validateReturnElementCodecType(
          body,
          className,
          returned,
          codec,
        );
        return;
      }
      // array() without codec: only JSON-native list.
      if (returned is InterfaceType && _isListType(returned)) return;
      throw InvalidGenerationSourceError(
        'The @A2uiGenFunction body "$className.$callMethodName" returns '
        '"$returned", but returnType array() without a codec only allows a '
        'JSON-native List return (for example List<Map<String, Object?>>). '
        'Use `A2uiFunctionReturn.array(codec: <codec>)` for typed element '
        'DTOs, return a JSON list, or use `A2uiFunctionReturn.any()`.',
        element: body,
      );
    }

    // Scalar/array/validationResult family checks.
    if (_returnTypeAccepts(wire, returned)) return;
    throw InvalidGenerationSourceError(
      'The @A2uiGenFunction body "$className.$callMethodName" returns "$returned", '
      'which is not assignable to the declared returnType "${declared.variantName}".',
      element: body,
    );
  }

  void _validateReturnCodecType(
    MethodElement body,
    String className,
    DartType returned,
    CodecRef codec, {
    String variant = 'object',
  }) {
    final String actual = _normalizedTypeDisplay(returned);
    final String expected = codec.typeArgument.replaceAll('?', '').trim();
    if (actual == expected) return;
    // allow nullable actual matching non-nullable codec type argument
    if (actual == '$expected?' || actual.replaceAll('?', '') == expected) {
      return;
    }
    throw InvalidGenerationSourceError(
      'The @A2uiGenFunction "$className" declares a $variant() return codec for '
      '"$expected", but the call() method returns "$returned". The codec type '
      'must match the Dart return type.',
      element: body,
    );
  }

  /// Validates the array() item codec: the codec's `T` must be the element type
  /// of the returned `List<T>` (the D10 element-codec convention — the codec is
  /// the ITEM type, never the whole list type). A bare `List` return or a
  /// non-list return fails naming the item-type remedy.
  ///
  /// Nullability: the emitted per-item encode is `__item as T`, so a NON-NULL
  /// item codec on a NULLABLE element type would crash on a null item at
  /// runtime; the combination is rejected. A nullable item codec (`A2uiCodec<T?>`)
  /// on a nullable element type is allowed (the cast `__item as T?` accepts
  /// null, and a nullable codec's `encode` handles it).
  void _validateReturnElementCodecType(
    MethodElement body,
    String className,
    DartType returned,
    CodecRef codec,
  ) {
    final String expected = codec.typeArgument.replaceAll('?', '').trim();
    final bool codecNullable = codec.typeArgument.endsWith('?');
    if (returned is! InterfaceType || !_isListType(returned)) {
      throw InvalidGenerationSourceError(
        'The @A2uiGenFunction "$className" declares an array() return codec '
        'for item type "$expected", but the call() method returns '
        '"$returned", which is not a List. Declare `A2uiFunctionReturn.array('
        'codec: <codec>)` only on a List return, or use '
        '`A2uiFunctionReturn.object(codec: <codec>)` for a typed object.',
        element: body,
      );
    }
    final DartType elementType = CodecRegistry.listElementTypeOf(returned)!;
    final String actual = _normalizedTypeDisplay(elementType);
    final bool elementNullable = actual.endsWith('?');
    if (actual == expected) return;
    // A nullable element matching a non-nullable codec type argument is a
    // runtime crash risk (the per-item `as T` cast rejects a null item), so it
    // is rejected; only a nullable codec accepts a nullable element.
    if (!codecNullable && actual == '$expected?') {
      throw InvalidGenerationSourceError(
        'The @A2uiGenFunction "$className" declares an array() return codec '
        'for the non-nullable item type "$expected", but the call() method '
        'returns "$returned", whose items are nullable. A non-nullable item '
        'codec cannot encode a null item. Use a nullable item codec '
        '(A2uiCodec<$expected?>) or return a List<$expected>.',
        element: body,
      );
    }
    if (!elementNullable && actual.replaceAll('?', '') == expected) {
      // A non-nullable element under a nullable codec type argument is safe:
      // the cast `__item as T?` accepts a non-null item.
      return;
    }
    throw InvalidGenerationSourceError(
      'The @A2uiGenFunction "$className" declares an array() return codec for '
      'item type "$expected", but the call() method returns '
      '"$returned". The array codec type must match the item type of the '
      'Dart return type.',
      element: body,
    );
  }

  String _normalizedTypeDisplay(DartType type) {
    final String display = type.getDisplayString();
    return display;
  }

  bool _isJsonNativeMap(DartType type) {
    if (type is! InterfaceType) return false;
    if (!type.isDartCoreMap) return false;
    // Accept Map<String, ...> (json-native object). Reject raw Map<dynamic,dynamic> only?
    // Be permissive for Map<String, Object?> / Map<String, dynamic>.
    if (type.typeArguments.length != 2) return true;
    final DartType key = type.typeArguments[0];
    return key.isDartCoreString;
  }

  /// Infers the [A2uiReturnType] a body returning [returned] publishes — the
  /// reader's answer when `@A2uiGenFunction` omits `returnType:`. The exact inverse
  /// of [_returnTypeAccepts]'s family table (same order, so the inference always
  /// satisfies the declared-side check).
  A2uiReturnType inferReturnType(DartType returned) {
    if (returned.isDartCoreString) return A2uiReturnType.string;
    if (returned.isDartCoreInt ||
        returned.isDartCoreDouble ||
        returned.isDartCoreNum) {
      return A2uiReturnType.number;
    }
    if (returned.isDartCoreBool) return A2uiReturnType.boolean;
    if (returned is InterfaceType && _isListType(returned)) {
      return A2uiReturnType.array;
    }
    if (returned is InterfaceType &&
        returned.element.name == validationResultName) {
      return A2uiReturnType.validationResult;
    }
    if (returned is VoidType) return A2uiReturnType.void_;
    if (_isJsonNativeMap(returned)) return A2uiReturnType.object;
    // Bare Object/dynamic: inferred as object (legacy permissive).
    final String dn = returned.getDisplayString();
    if (dn == 'dynamic' || dn == 'Object' || dn == 'Object?') {
      return A2uiReturnType.object;
    }
    return A2uiReturnType.object;
  }

  /// Whether a body returning [returned] satisfies the declared [returnType] —
  /// the lenient, family-level check.
  bool _returnTypeAccepts(A2uiReturnType returnType, DartType returned) {
    return switch (returnType) {
      A2uiReturnType.string => returned.isDartCoreString,
      A2uiReturnType.number =>
        returned.isDartCoreInt ||
            returned.isDartCoreDouble ||
            returned.isDartCoreNum,
      A2uiReturnType.boolean => returned.isDartCoreBool,
      A2uiReturnType.array =>
        returned is InterfaceType && _isListType(returned),
      A2uiReturnType.object =>
        _isJsonNativeMap(returned) || returned.isDartCoreObject,
      A2uiReturnType.validationResult =>
        returned is InterfaceType &&
            returned.element.name == validationResultName,
      A2uiReturnType.any => true,
      A2uiReturnType.void_ => returned is VoidType,
    };
  }

  bool _isNamedRef(DartType type, Set<String> names) {
    if (type case final InterfaceType interface) {
      return names.contains(interface.element.name);
    }
    return false;
  }

  bool _isListType(InterfaceType type) =>
      type.isDartCoreList && type.typeArguments.length == 1;
}
