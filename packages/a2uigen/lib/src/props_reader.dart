/// Reads an `@A2uiGenComponent` / `@A2uiGenFunction` annotated implementation class
/// into a [PropsModel] / [FunctionModel], classified by *Dart type*, not schema
/// heuristics.
///
/// The annotated class is the anchor. The `@A2uiGenComponent` class declares a
/// static `build` method whose named parameters are the A2UI props plus any
/// injected framework services (`BuildContext`, `A2uiGenNode`). The
/// `@A2uiGenFunction` class declares a static `call` method whose named
/// parameters are the A2UI args plus any injected `DataContext`. There is no
/// top-level Props/Args class parameter.
///
/// Nested `@A2uiGenProps()` classes are still read (for nested object fields)
/// through their primary constructor.
library;

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/constant/value.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:source_gen/source_gen.dart';

import 'annotation_checkers.dart';

import 'package:a2uigen_annotation/annotations.dart'
    show FunctionSpec, A2uiFunctionReturn;

import 'annotation_reader.dart';
import 'codec_registry.dart';
import 'const_eval.dart';
import 'element_reader.dart';
import 'prop_classifier.dart';
import 'prop_validator.dart';
import 'props_model.dart';

/// Resolves `@A2uiGenComponent` / `@A2uiGenFunction` classes into models.
class PropsReader {
  /// Creates a reader.
  PropsReader() {
    _classifier.onReadNested = (InterfaceElement nested) =>
        _readNestedProps(nested, component: null, validate: false);
  }

  final ElementReader _reader = ElementReader();
  late final AnnotationReader _annotations = AnnotationReader(_reader);
  late final PropClassifier _classifier = PropClassifier(_reader, _annotations);
  final PropValidator _validator = PropValidator();

  /// Resolves an `@A2uiGenComponent`-annotated class into a [PropsModel].
  PropsModel readProps(InterfaceElement componentClass) {
    try {
      return _readProps(componentClass);
    } finally {
      AnnotationReader.clearRefClassResolver();
    }
  }

  PropsModel _readProps(InterfaceElement componentClass) {
    if (_annotations.hasResolvableForeignA2uiAnnotation(componentClass)) {
      rejectForeignA2uiAnnotations(componentClass);
    }
    final bool isComponent = _annotations.hasAnnotationNamed(
      componentClass,
      'A2uiGenComponent',
    );
    if (!isComponent) {
      // Nested @A2uiGenProps class route.
      return _readNestedProps(
        componentClass,
        component: null,
        checkChildren: false,
        validate: false,
      );
    }

    final String className = componentClass.name ?? '';
    final ComponentAnnotation component = _annotations.readComponentAnnotation(
      componentClass,
    );
    final String baseName = '\$$className';
    _validator.checkSuperBaseName(componentClass, className, baseName);
    final MethodElement builder = _validator.businessMethod(
      componentClass,
      PropValidator.buildMethodName,
    );

    _annotations.library = componentClass.library;
    _classifier.library = componentClass.library;

    final _ParamSplit split = _splitParams(
      owner: componentClass,
      method: builder,
      methodName: PropValidator.buildMethodName,
      kind: _OwnerKind.component,
    );

    // Read prop fields from non-service named params.
    final List<PropFieldEntry> fields = <PropFieldEntry>[];
    for (final FormalParameterElement parameter in split.propParams) {
      fields.add(
        _classifier.readField(
          componentClass,
          parameter,
          componentValidate: component.validate,
          dartDefault: _dartDefaultOf(parameter),
        ),
      );
    }

    _validateCallReturnCompatibility(componentClass, fields);

    final List<String>? allowedChildren = component.allowedChildren;
    final bool allowAnyChild = component.allowAnyChild;
    _validator.checkChildConsistency(
      componentClass,
      className,
      fields,
      allowedChildren,
      allowAnyChild: allowAnyChild,
      componentClassName: className,
    );

    final List<CodecRef> codecs = _annotations.readCodecsList(
      componentClass,
      'A2uiGenComponent',
      className: className,
    );
    final Map<String, Object?>? traits = _readTraits(
      componentClass,
      annotationName: 'A2uiGenComponent',
      fieldName: 'traits',
    );
    // D9: no duplicate codecs at one level.
    CodecRegistry.validateNoDuplicateCodecs(
      codecs: codecs,
      levelName: '@A2uiGenComponent',
      ownerName: className,
      element: componentClass,
    );
    final CodecRegistry registry = CodecRegistry.shipped();
    for (final PropFieldEntry field in fields) {
      final String typeKey = CodecRegistry.typeKeyOfField(field);
      final ResolvedCodec resolved = registry.resolveFieldByTypeKey(
        field: field,
        typeKey: typeKey,
        listElementTypeKey: CodecRegistry.listElementTypeKeyOf(typeKey),
        propsClassName: className,
        element: componentClass,
        catalogCodecs: const <CodecRef>[],
        propsCodecs: codecs,
      );
      if (resolved.kind == ResolvedCodecKind.provided &&
          resolved.codec != null) {
        field.resolvedCodec = resolved.codec;
      }
    }

    return PropsModel(
      componentName: component.name ?? '',
      propsClassName: className,
      componentClassName: className,
      componentBaseName: baseName,
      builderName: PropValidator.buildMethodName,
      fields: fields,
      description: component.description,
      allowedParents: component.allowedParents,
      allowedChildren: allowedChildren,
      allowAnyChild: allowAnyChild,
      validate: component.validate,
      codecs: codecs,
      traits: traits,
      serviceParams: split.services,
      directParams: true,
    );
  }

  /// Resolves an `@A2uiGenFunction`-annotated class into a [FunctionModel].
  FunctionModel readFunction(InterfaceElement functionClass) {
    try {
      return _readFunction(functionClass);
    } finally {
      AnnotationReader.clearRefClassResolver();
    }
  }

  FunctionModel _readFunction(InterfaceElement functionClass) {
    final String className = functionClass.name ?? '';
    final FunctionAnnotation function = _annotations.readFunctionAnnotation(
      functionClass,
    );
    final String baseName = '\$$className';
    _validator.checkSuperBaseName(functionClass, className, baseName);
    final MethodElement body = _validator.businessMethod(
      functionClass,
      PropValidator.callMethodName,
    );

    _annotations.library = functionClass.library;
    _classifier.library = functionClass.library;

    final _ParamSplit split = _splitParams(
      owner: functionClass,
      method: body,
      methodName: PropValidator.callMethodName,
      kind: _OwnerKind.function,
    );

    final bool bodyReturnsVoid = body.type.returnType is VoidType;
    final String bodyReturnType = body.type.returnType.getDisplayString();
    final ReturnAnnotation? declaredReturn = function.returnType;
    final A2uiReturnType inferredWire = _validator.inferReturnType(
      body.type.returnType,
    );
    final A2uiReturnType returnType = declaredReturn?.wireType ?? inferredWire;

    final List<PropFieldEntry> fields = <PropFieldEntry>[];
    for (final FormalParameterElement parameter in split.propParams) {
      fields.add(
        _classifier.readField(
          functionClass,
          parameter,
          componentValidate: null,
          dartDefault: _dartDefaultOf(parameter),
        ),
      );
    }

    _validateCallReturnCompatibility(functionClass, fields);

    final List<CodecRef> codecs = _annotations.readCodecsList(
      functionClass,
      'A2uiGenFunction',
      className: className,
    );
    CodecRegistry.validateNoDuplicateCodecs(
      codecs: codecs,
      levelName: '@A2uiGenFunction',
      ownerName: className,
      element: functionClass,
    );
    // D9: resolve each arg param's codec against the function-level codecs
    // (level 3) and the field's own codec: (level 4), so the winning codec's
    // schema reaches emitArgs' field emission instead of the kind-default
    // union. The function args route is deliberately lenient about types (an
    // opaque custom type is accepted, its decode handwritten), so the match is
    // provided-codec-only and never fails the build: no match leaves the
    // field on its kind-default shape.
    final CodecRegistry registry = CodecRegistry.shipped();
    for (final PropFieldEntry field in fields) {
      final String typeKey = CodecRegistry.typeKeyOfField(field);
      final CodecRef? match = registry.matchProvidedCodec(
        typeKey: typeKey,
        listElementTypeKey: CodecRegistry.listElementTypeKeyOf(typeKey),
        fieldCodec: field.codec,
        propsCodecs: codecs,
      );
      if (match != null) field.resolvedCodec = match;
    }
    final Map<String, Object?>? traits = _readTraits(
      functionClass,
      annotationName: 'A2uiGenFunction',
      fieldName: 'traits',
    );

    CodecRef? resolvedReturnCodec = declaredReturn?.codec;
    if (resolvedReturnCodec == null && declaredReturn?.isObject == true) {
      // Optional fallback: function-level codec matching the return type key.
      final String returnTypeKey = _returnTypeKey(body.type.returnType);
      if (returnTypeKey != 'dynamic' && returnTypeKey != 'void') {
        final List<CodecRef> matches = codecs
            .where(
              (CodecRef c) =>
                  c.typeArgument.replaceAll('?', '') == returnTypeKey,
            )
            .toList();
        if (matches.length == 1) {
          resolvedReturnCodec = matches.single;
        }
      }
    } else if (resolvedReturnCodec == null &&
        declaredReturn?.isArray == true) {
      // The array codec is an ITEM codec (D10 element convention): the
      // function-level fallback matches a codec whose type argument is the
      // list's element type, not the whole List type.
      final DartType? elementType = CodecRegistry.listElementTypeOf(
        body.type.returnType,
      );
      if (elementType != null) {
        final String elementKey = CodecRegistry.nonNullableTypeKey(elementType);
        final List<CodecRef> matches = codecs
            .where(
              (CodecRef c) =>
                  c.typeArgument.replaceAll('?', '') == elementKey,
            )
            .toList();
        if (matches.length == 1) {
          resolvedReturnCodec = matches.single;
        }
      }
    }

    // Validate return type (keeps existing check behavior).
    _validator.validateFunctionReturn(
      body,
      className,
      body.type.returnType,
      declaredReturn,
      resolvedReturnCodec: resolvedReturnCodec,
    );

    return FunctionModel(
      functionName: function.name ?? '',
      argsClassName: className,
      functionClassName: className,
      functionBaseName: baseName,
      bodyName: PropValidator.callMethodName,
      bodyReturnType: bodyReturnType,
      fields: fields,
      returnType: returnType,
      returnTypeDeclared: true,
      bodyReturnsVoid: bodyReturnsVoid,
      description: function.description,
      allowedCallers: function.allowedCallers,
      requiresUserActivation: function.requiresUserActivation,
      topAnyOf: null,
      traits: traits,
      codecs: codecs,
      serviceParams: split.services,
      directParams: true,
      returnCodec: declaredReturn?.codec,
      resolvedReturnCodec: resolvedReturnCodec,
      declaredReturnVariant: declaredReturn?.variantName,
    );
  }

  // ---------------------------------------------------------------------------
  // Nested @A2uiGenProps class reading (nested object/value models)
  // ---------------------------------------------------------------------------

  PropsModel _readNestedProps(
    InterfaceElement propsClass, {
    required ComponentAnnotation? component,
    bool checkChildren = true,
    bool? validate,
    String componentClassName = '',
    String componentBaseName = '',
    MethodElement? builder,
  }) {
    final String propsName = propsClass.name ?? '';
    _annotations.library = propsClass.library;
    _classifier.library = propsClass.library;
    final ConstructorElement constructor = _propsConstructor(propsClass);

    final List<PropFieldEntry> fields = <PropFieldEntry>[];
    for (final FormalParameterElement parameter
        in constructor.formalParameters) {
      final String? name = parameter.name;
      if (name == null || parameter.isPositional) {
        throw InvalidGenerationSourceError(
          'The @A2uiGenProps class "$propsName" must declare only named '
          'constructor parameters; "$propsName" has a positional one.',
          element: propsClass,
        );
      }
      if (_classifier.writableParameterFormFailure(parameter)) {
        _classifier.checkWritableParameterForm(propsClass, parameter);
      }
      if (!_classifier.isPlainPropertyParameter(parameter)) {
        throw InvalidGenerationSourceError(
          'The @A2uiGenProps class "$propsName" declares the parameter "$name" '
          'in an unsupported form: only plain `final` named parameters are '
          'props; field formals (this.x / super.x) and var parameters are '
          'rejected.',
          element: propsClass,
        );
      }
      fields.add(
        _classifier.readField(
          propsClass,
          parameter,
          componentValidate: validate,
          dartDefault: _dartDefaultOf(parameter),
        ),
      );
    }

    _validateCallReturnCompatibility(propsClass, fields);

    final List<String>? allowedChildren = component?.allowedChildren;
    final bool allowAnyChild = component?.allowAnyChild ?? false;
    if (checkChildren) {
      _validator.checkChildConsistency(
        propsClass,
        propsName,
        fields,
        allowedChildren,
        allowAnyChild: allowAnyChild,
        componentClassName: componentClassName,
      );
    }

    final String componentName = component?.name ?? propsName;
    final List<CodecRef> codecs = _annotations.readCodecsList(
      propsClass,
      'A2uiGenProps',
      className: propsName,
    );
    final Map<String, Object?>? traits = _readTraits(
      propsClass,
      annotationName: 'A2uiGenProps',
      fieldName: 'traits',
    );
    CodecRegistry.validateNoDuplicateCodecs(
      codecs: codecs,
      levelName: '@A2uiGenProps',
      ownerName: propsName,
      element: propsClass,
    );
    final CodecRegistry registry = CodecRegistry.shipped();
    for (final PropFieldEntry field in fields) {
      final String typeKey = CodecRegistry.typeKeyOfField(field);
      final ResolvedCodec resolved = registry.resolveFieldByTypeKey(
        field: field,
        typeKey: typeKey,
        listElementTypeKey: CodecRegistry.listElementTypeKeyOf(typeKey),
        propsClassName: propsName,
        element: propsClass,
        catalogCodecs: const <CodecRef>[],
        propsCodecs: codecs,
      );
      if (resolved.kind == ResolvedCodecKind.provided &&
          resolved.codec != null) {
        field.resolvedCodec = resolved.codec;
      }
    }
    return PropsModel(
      componentName: componentName,
      propsClassName: propsName,
      componentClassName: componentClassName,
      componentBaseName: componentBaseName,
      builderName: builder == null ? '' : PropValidator.buildMethodName,
      fields: fields,
      description: component?.description,
      allowedParents: component?.allowedParents,
      allowedChildren: allowedChildren,
      allowAnyChild: allowAnyChild,
      validate: validate,
      codecs: codecs,
      traits: traits,
      directParams: false,
    );
  }

  // ---------------------------------------------------------------------------
  // Param splitting / service detection
  // ---------------------------------------------------------------------------

  _ParamSplit _splitParams({
    required InterfaceElement owner,
    required MethodElement method,
    required String methodName,
    required _OwnerKind kind,
  }) {
    final List<FormalParameterElement> positional = method.formalParameters
        .where((FormalParameterElement p) => p.isPositional)
        .toList();
    if (positional.isNotEmpty) {
      throw InvalidGenerationSourceError(
        'The @A2ui${kind == _OwnerKind.component ? 'Component' : 'Function'} '
        '"${owner.name}" method "$methodName" must declare only named parameters; '
        'positional parameters are not supported.',
        element: method,
      );
    }

    final List<ServiceParam> services = <ServiceParam>[];
    final List<FormalParameterElement> propParams = <FormalParameterElement>[];
    final Set<ServiceParamKind> seenServices = <ServiceParamKind>{};

    for (final FormalParameterElement parameter in method.formalParameters) {
      final _ServiceMatch? match = _matchService(parameter.type, kind);
      if (match != null) {
        if (match.unsupportedReason != null) {
          throw InvalidGenerationSourceError(
            'The @A2ui${kind == _OwnerKind.component ? 'Component' : 'Function'} '
            '"${owner.name}" method "$methodName" declares parameter '
            '"${parameter.name}" with unsupported service type '
            '"${parameter.type.getDisplayString()}": ${match.unsupportedReason}',
            element: method,
          );
        }
        final ServiceParamKind serviceKind = match.kind!;
        if (!seenServices.add(serviceKind)) {
          throw InvalidGenerationSourceError(
            'The @A2ui${kind == _OwnerKind.component ? 'Component' : 'Function'} '
            '"${owner.name}" method "$methodName" declares duplicate injected '
            'service "${serviceKind.name}" (parameter "${parameter.name}").',
            element: method,
          );
        }
        services.add(
          ServiceParam(name: parameter.name ?? '', kind: serviceKind),
        );
        continue;
      }
      propParams.add(parameter);
    }
    return _ParamSplit(services: services, propParams: propParams);
  }

  _ServiceMatch? _matchService(DartType type, _OwnerKind ownerKind) {
    String? name;
    InterfaceElement? element;
    if (type is InterfaceType) {
      element = type.element;
      name = element.name;
    } else if (type is FunctionType) {
      name = type.alias?.element.name;
    }
    if (name == null) return null;

    // Recognize BuildContext (Flutter) by name.
    if (name == 'BuildContext') {
      if (ownerKind != _OwnerKind.component) {
        return const _ServiceMatch.unsupported(
          'BuildContext is only supported for component build methods.',
        );
      }
      return const _ServiceMatch(ServiceParamKind.buildContext);
    }

    // Recognize A2uiGenNode by declared name.
    if (name == a2uiNodeClassName) {
      if (ownerKind != _OwnerKind.component) {
        return const _ServiceMatch.unsupported(
          'A2uiGenNode is only supported for component build methods.',
        );
      }
      return const _ServiceMatch(ServiceParamKind.node);
    }

    // Recognize DataContext by name.
    if (name == 'DataContext') {
      if (ownerKind != _OwnerKind.function) {
        return const _ServiceMatch.unsupported(
          'DataContext is only supported for function call methods.',
        );
      }
      return const _ServiceMatch(ServiceParamKind.dataContext);
    }

    // Recognize ChildWidgetBuilder (A2UI) by name.
    if (name == 'ChildWidgetBuilder') {
      if (ownerKind != _OwnerKind.component) {
        return const _ServiceMatch.unsupported(
          'ChildWidgetBuilder is only supported for component build methods.',
        );
      }
      return const _ServiceMatch(ServiceParamKind.buildChild);
    }

    // Known wrong-service-name hints by common names? No guessing. If it's not a
    // known service type, it's not a service.
    return null;
  }

  // ---------------------------------------------------------------------------
  // Helpers (nested class reading)
  // ---------------------------------------------------------------------------

  ConstructorElement _propsConstructor(InterfaceElement propsClass) {
    final String propsName = propsClass.name ?? '';
    for (final ConstructorElement constructor in propsClass.constructors) {
      if (constructor.isPrivate) {
        throw InvalidGenerationSourceError(
          'The @A2uiGenProps class "$propsName" declares a private constructor; '
          'a props class supports only the generated concrete implementation '
          '(implements), so remove it.',
          element: propsClass,
        );
      }
    }
    final ConstructorElement? primary = propsClass.primaryConstructor;
    if (primary == null || primary.formalParameters.isEmpty) {
      // Allow empty primary constructors? old code required non-empty.
      if (primary == null) {
        throw InvalidGenerationSourceError(
          'The @A2uiGenProps class "$propsName" declares no primary constructor '
          'to read its properties from. Declare it as '
          '"abstract class $propsName({final ...}) with _\$$propsName;" — the '
          'redirecting const factory route is deleted.',
          element: propsClass,
        );
      }
      // empty is ok for nested? keep old behavior only when null.
      if (primary.formalParameters.isEmpty) {
        throw InvalidGenerationSourceError(
          'The @A2uiGenProps class "$propsName" declares no primary constructor '
          'to read its properties from. Declare it as '
          '"abstract class $propsName({final ...}) with _\$$propsName;" — the '
          'redirecting const factory route is deleted.',
          element: propsClass,
        );
      }
    }
    return primary;
  }

  Object? _dartDefaultOf(FormalParameterElement parameter) {
    final AstNode? node = _reader.annotationNode(parameter);
    if (node is! FormalParameter) return null;
    final Expression? value = node.defaultClause?.value;
    if (value == null) return null;
    final Object? folded = evaluateExpression(value);
    if (folded != null) return folded;
    if (value is NullLiteral) return null;
    if (parameter.hasDefaultValue) {
      final DartObject? constVal = parameter.computeConstantValue();
      if (constVal != null && !constVal.isNull) {
        final Object? plain = _dartObjectDefault(constVal);
        if (plain != null) return plain;
      }
    }
    return const DartDefaultMarker();
  }

  Object? _dartObjectDefault(DartObject value) {
    final String? s = value.toStringValue();
    if (s != null) return s;
    final bool? b = value.toBoolValue();
    if (b != null) return b;
    final int? i = value.toIntValue();
    if (i != null) return i;
    final double? d = value.toDoubleValue();
    if (d != null) return d;
    final DartType? type = value.type;
    final Element? el = type?.element;
    if (el is EnumElement) {
      for (final FieldElement f in el.fields) {
        final bool isEnumConstant = f.isEnumConstant;
        final bool isStatic = f.isStatic;
        bool isSynthetic = false;
        try {
          isSynthetic = (f as dynamic).isSynthetic == true;
        } catch (_) {}
        if (isEnumConstant || isStatic || isSynthetic) continue;
        final String? name = f.name;
        if (name == null || name.isEmpty) continue;
        final DartObject? fieldVal = value.getField(name);
        final String? wire = fieldVal?.toStringValue();
        if (wire != null) return wire;
      }
    }
    return null;
  }

  void _validateCallReturnCompatibility(
    InterfaceElement owner,
    List<PropFieldEntry> fields,
  ) {
    for (final PropFieldEntry field in fields) {
      final List<FunctionSpec>? calls = field.calls;
      if (calls == null) continue;
      for (final FunctionSpec spec in calls) {
        final A2uiFunctionReturn? rt = spec.returnType;
        if (rt == null) continue; // backward compat
        final A2uiReturnType wire = rt.wireType;
        final bool ok = switch (field.kind) {
          PropFieldKind.string || PropFieldKind.enumerated =>
            wire == A2uiReturnType.string || wire == A2uiReturnType.any,
          PropFieldKind.number =>
            wire == A2uiReturnType.number || wire == A2uiReturnType.any,
          PropFieldKind.boolean =>
            wire == A2uiReturnType.boolean || wire == A2uiReturnType.any,
          PropFieldKind.stringList ||
          PropFieldKind.booleanList ||
          PropFieldKind.numberList ||
          PropFieldKind.arrayOfNestedProps =>
            wire == A2uiReturnType.array || wire == A2uiReturnType.any,
          PropFieldKind.nestedProps =>
            wire == A2uiReturnType.object || wire == A2uiReturnType.any,
          PropFieldKind.writable =>
            wire == A2uiReturnType.string ||
                wire == A2uiReturnType.number ||
                wire == A2uiReturnType.boolean ||
                wire == A2uiReturnType.any,
          PropFieldKind.any || PropFieldKind.dynamicValue => true,
          PropFieldKind.child ||
          PropFieldKind.childList ||
          PropFieldKind.action => false,
        };
        if (ok) continue;
        throw InvalidGenerationSourceError(
          'Field "${field.name}" of "${owner.name}" declares @call to function '
          '"${spec.name}" returning "${wire.name}", which is not compatible with '
          'a ${field.kind.name} property.',
          element: owner,
        );
      }
    }
  }

  String _returnTypeKey(DartType type) {
    if (type is VoidType) return 'void';
    String display = type.getDisplayString();
    // Normalize nullable to non-nullable key (as field keys do).
    if (display.endsWith('?')) {
      display = display.substring(0, display.length - 1);
    }
    // Normalize common aliases.
    display = display.replaceAll(' ', '');
    if (type is InterfaceType) {
      final String name = type.element.name ?? display;
      if (type.typeArguments.isEmpty) return name;
      final String args = type.typeArguments
          .map((DartType a) {
            String d = a.getDisplayString();
            if (d.endsWith('?')) d = d.substring(0, d.length - 1);
            return d.replaceAll(' ', '');
          })
          .join(', ');
      return '$name<$args>';
    }
    return display;
  }

  Map<String, Object?>? _readTraits(
    InterfaceElement element, {
    required String annotationName,
    required String fieldName,
  }) {
    final DartObject? value = _annotations.annotationValue(
      element,
      annotationName,
    );
    final DartObject? traits = value?.getField(fieldName);
    if (traits == null || traits.isNull) return null;
    return _dartObjectToMap(traits);
  }

  Map<String, Object?>? _dartObjectToMap(DartObject object) {
    final Map<DartObject?, DartObject?>? map = object.toMapValue();
    if (map == null) return null;
    final Map<String, Object?> out = <String, Object?>{};
    for (final MapEntry<DartObject?, DartObject?> entry in map.entries) {
      final String? key = entry.key?.toStringValue();
      if (key == null) continue;
      out[key] = _dartObjectToValue(entry.value);
    }
    return out;
  }

  Object? _dartObjectToValue(DartObject? value) {
    if (value == null || value.isNull) return null;
    final String? s = value.toStringValue();
    if (s != null) return s;
    final bool? b = value.toBoolValue();
    if (b != null) return b;
    final int? i = value.toIntValue();
    if (i != null) return i;
    final double? d = value.toDoubleValue();
    if (d != null) return d;
    final List<DartObject>? list = value.toListValue();
    if (list != null) {
      return <Object?>[for (final DartObject e in list) _dartObjectToValue(e)];
    }
    final Map<DartObject?, DartObject?>? map = value.toMapValue();
    if (map != null) {
      final Map<String, Object?> out = <String, Object?>{};
      for (final MapEntry<DartObject?, DartObject?> entry in map.entries) {
        final String? key = entry.key?.toStringValue();
        if (key == null) continue;
        out[key] = _dartObjectToValue(entry.value);
      }
      return out;
    }
    return null;
  }
}

enum _OwnerKind { component, function }

class _ParamSplit {
  const _ParamSplit({required this.services, required this.propParams});
  final List<ServiceParam> services;
  final List<FormalParameterElement> propParams;
}

class _ServiceMatch {
  const _ServiceMatch(this.kind) : unsupportedReason = null;
  const _ServiceMatch.unsupported(this.unsupportedReason) : kind = null;
  final ServiceParamKind? kind;
  final String? unsupportedReason;
}
