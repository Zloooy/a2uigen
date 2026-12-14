/// Reads an `@A2uiGenComponent` / `@A2uiGenFunction` annotated implementation class
/// into a [PropsModel] / [FunctionModel], classified by *Dart type*, not schema
/// heuristics.
///
/// The unified annotated implementation class is the reader's anchor: the
/// `@A2uiGenComponent` class declares its business logic as a **static** `build`
/// method and the `@A2uiGenFunction` class as a **static** `call` method, each
/// extending the generated `$`-base. The reader locates that method, validates
/// it, and reads the props/args class off the method parameter's *declared
/// type* — never a name derived from a class name by suffix arithmetic.
///
/// The props class is the single source of truth for the schema: the reader
/// resolves its **primary constructor** through the element model. Unknown field
/// types, a child field beside `allowedChildren: []`, and method-arity
/// mismatches fail the build with an [InvalidGenerationSourceError].
///
/// Annotations are matched *structurally*, by declared class name, and the
/// child/action ref types are recognized by name (`A2uiGenNodeRef`, `A2uiActionRef`).
///
/// This file is the facade; the jobs live in `props_model.dart`,
/// `annotation_reader.dart`, `const_eval.dart`, `prop_classifier.dart`, and
/// `prop_validator.dart`.
library;

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/constant/value.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:source_gen/source_gen.dart';

import 'annotation_checkers.dart';
import 'annotation_reader.dart';
import 'codec_registry.dart';
import 'const_eval.dart';
import 'element_reader.dart';
import 'prop_classifier.dart';
import 'prop_validator.dart';
import 'props_model.dart';

/// Resolves `@A2uiGenProps()` classes into [PropsModel]s through the element model.
class PropsReader {
  /// Creates a reader.
  PropsReader() {
    _classifier.onReadNested = (InterfaceElement nested) =>
        _read(nested, component: null, validate: false);
  }

  /// Parses annotated declarations for the AST fallback: the route taken when an
  /// annotation's constant cannot be computed.
  final ElementReader _reader = ElementReader();

  /// Structural annotation matching (constant route, then declaration AST).
  late final AnnotationReader _annotations = AnnotationReader(_reader);

  /// Field-kind decision, incl. the enum-class contract.
  late final PropClassifier _classifier = PropClassifier(_reader, _annotations);

  /// Builder / function-signature / child consistency checks.
  final PropValidator _validator = PropValidator();

  /// Resolves the `@A2uiGenComponent`-annotated implementation class
  /// [componentClass] into a [PropsModel]. The class is the anchor: the reader
  /// locates its **static** `build` method, validates the `$<Pascal>Component`
  /// superclass, and reads the props class off the `build` method's
  /// props-parameter *declared type*. A class with no `@A2uiGenComponent` is a
  /// nested props class: read on its own, component-side checks skipped.
  ///
  /// Validation (each failure throws [InvalidGenerationSourceError]): the class
  /// declares a static `build` method; extends the generated `$`-base; every
  /// field's Dart type + annotation classifies; a child field beside an empty
  /// `allowedChildren` is rejected; and the `build` arity matches the model
  /// (three for a leaf, four for a child-bearing component).
  PropsModel readProps(InterfaceElement componentClass) {
    try {
      return _readProps(componentClass);
    } finally {
      AnnotationReader.clearRefClassResolver();
    }
  }

  PropsModel _readProps(InterfaceElement componentClass) {
    // Recognition is a canonical-URI checker call. The foreign /
    // genuinely-unresolved gate runs here, before the component / nested
    // decision, so an element carrying a same-named annotation from a foreign
    // library fails the build naming both URIs rather than being silently
    // skipped. The gate is keyed on the element model only and is silent for a
    // stand-in library (the analyzer's `synthetic:` scheme, or a temp-path test
    // harness): the fixtures declare the annotation shapes beside the host, so
    // no URI can confirm the annotation package there and the checkers / AST
    // routes own the element. An annotation class that does not resolve at all
    // is likewise not a trigger here — reported by
    // [AnnotationReader.readComponentAnnotation] /
    // [AnnotationReader.readFunctionAnnotation] once the element is on the
    // component / function route.
    if (_annotations.hasResolvableForeignA2uiAnnotation(componentClass)) {
      rejectForeignA2uiAnnotations(componentClass);
    }
    final bool isComponent = _annotations.hasAnnotationNamed(
      componentClass,
      'A2uiGenComponent',
    );
    if (!isComponent) {
      // The nested route: a props class with no @A2uiGenComponent of its own. No
      // build method, no superclass convention, no allowedChildren of its own.
      return _read(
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
    final InterfaceElement propsClass = propsClassOfBuildParameter(
      component,
      componentClass,
      builder,
    );
    // The child-vs-allowedChildren check runs only for a component.
    return _read(
      propsClass,
      component: component,
      checkChildren: true,
      validate: component.validate,
      componentClassName: className,
      componentBaseName: baseName,
      builder: builder,
    );
  }

  /// Resolves the `@A2uiGenFunction`-annotated implementation class [functionClass]
  /// into a [FunctionModel]. The mirror of [readProps]: locates the static `call`
  /// method, validates the `$<Pascal>Function` superclass, and reads the args
  /// class off the first-parameter *declared type*. The args class is read through
  /// the *same* classifier as a component's props; the child-vs-`allowedChildren`
  /// check is skipped.
  ///
  /// Validation (each failure throws [InvalidGenerationSourceError]): the class
  /// declares a static `call` method; extends the generated `$`-base; the `call`
  /// method takes exactly two positional parameters; param 0's declared interface
  /// type is an `@A2uiGenProps()` class; param 1 is named `DataContext` by declared
  /// type name; and the return type is leniently assignable to the annotation's
  /// `returnType` (or inferred from the method's Dart signature when omitted).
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
    final InterfaceElement argsClass = argsClassOfCallParameter(
      functionClass,
      body,
    );
    // Whether the method's Dart return type is `void` — read before signature
    // validation. The generated `execute` forwards a void body as a statement.
    final bool bodyReturnsVoid = body.type.returnType is VoidType;
    // The Dart spelling of the declared return type — the emitter's void-vs-value
    // split reads it off the model beside the bool.
    final String bodyReturnType = body.type.returnType.getDisplayString();
    // The spelled `@A2uiGenFunction(returnType:)`, or the type inferred from the
    // method's Dart signature when omitted.
    final A2uiReturnType? declared = function.returnType;
    final A2uiReturnType returnType =
        declared ?? _validator.inferReturnType(body.type.returnType);
    final List<PropFieldEntry> fields = _readArgsFields(argsClass);
    _validator.validateFunctionSignature(body, argsClass, declared);
    final String argsName = argsClass.name ?? '';
    final List<CodecRef> codecs = _annotations.readCodecsList(
      argsClass,
      'A2uiGenProps',
      className: argsName,
    );
    // D9: two codecs for the same type inside one level are a build error.
    CodecRegistry.validateNoDuplicateCodecs(
      codecs: codecs,
      levelName: '@A2uiGenProps',
      ownerName: argsName,
      element: argsClass,
    );
    final Map<String, Object?>? traits = _readPropsTraits(argsClass);
    return FunctionModel(
      functionName: function.name ?? '',
      argsClassName: argsName,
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
    );
  }

  /// The args class [body]'s first positional parameter names: its declared
  /// `DartType`'s element when that resolves to an `@A2uiGenProps()` class, the
  /// declaration AST's `TypeAnnotation` lexeme resolved through the class's
  /// library when the type is an error type. A parameter that names no
  /// `@A2uiGenProps()` class fails the build naming the annotated class and the
  /// parameter type.
  InterfaceElement argsClassOfCallParameter(
    InterfaceElement functionClass,
    MethodElement body,
  ) {
    final List<FormalParameterElement> parameters = body.formalParameters;
    if (parameters.isEmpty) {
      throw InvalidGenerationSourceError(
        'The @A2uiGenFunction class "${functionClass.name}" declares a call '
        'method with no parameters; it must take the @A2uiGenProps args class as '
        'its first positional parameter.',
        element: body,
      );
    }
    return _propsClassOfParameter(
      functionClass,
      parameters.first,
      what: 'args',
    );
  }

  /// The props class [builder]'s third positional parameter names, read the same
  /// way as [argsClassOfCallParameter] reads the args class.
  InterfaceElement propsClassOfBuildParameter(
    ComponentAnnotation component,
    InterfaceElement componentClass,
    MethodElement builder,
  ) {
    final List<FormalParameterElement> parameters = builder.formalParameters;
    if (parameters.length < 3) {
      // The arity failure is the validator's message (it names the class and the
      // model's child mode); report it with a leaf-shaped probe model.
      _validator.validateBuilderSignature(
        builder,
        PropsModel(
          componentName: component.name ?? '',
          propsClassName: '',
          componentClassName: componentClass.name ?? '',
          componentBaseName: '\$${componentClass.name ?? ''}',
          builderName: PropValidator.buildMethodName,
          fields: const <PropFieldEntry>[],
          allowedChildren: const <String>[],
        ),
      );
      throw InvalidGenerationSourceError(
        'The @A2uiGenComponent class "${componentClass.name}" declares a build '
        'method with no props parameter; it must take exactly three positional '
        'parameters: (BuildContext, A2uiGenNode, <Props>).',
        element: builder,
      );
    }
    return _propsClassOfParameter(componentClass, parameters[2], what: 'props');
  }

  /// The `@A2uiGenProps()` class [parameter]'s declared type names: the element
  /// model first, the declaration AST lexeme through [owner]'s library as the
  /// error-type fallback. Fails the build naming the annotated class and the
  /// parameter type when the parameter names no such class.
  InterfaceElement _propsClassOfParameter(
    InterfaceElement owner,
    FormalParameterElement parameter, {
    required String what,
  }) {
    final DartType type = parameter.type;
    if (type is InterfaceType &&
        _annotations.hasAnnotationNamed(type.element, 'A2uiGenProps')) {
      return type.element;
    }
    final String declared = _declaredParameterType(parameter);
    if (declared.isNotEmpty) {
      final InterfaceElement? found =
          _annotations.declaredClass(declared) ??
          owner.library.getClass(declared);
      if (found != null &&
          _annotations.hasAnnotationNamed(found, 'A2uiGenProps')) {
        return found;
      }
    }
    throw InvalidGenerationSourceError(
      'The @A2ui${what == 'args' ? 'Function' : 'Component'} class '
      '"${owner.name}" must take the @A2uiGenProps $what class as its '
      '${what == 'args' ? 'first' : 'third'} positional parameter; that '
      'parameter is "$type".',
      element: owner,
    );
  }

  /// The written spelling of [parameter]'s declared type reduced to a bare
  /// identifier (the AST route's error-type recovery), or `''` when unavailable.
  String _declaredParameterType(FormalParameterElement parameter) {
    final AstNode? node = _reader.annotationNode(parameter);
    if (node is! FormalParameter) return '';
    return switch (node.type) {
      final NamedType named => named.name.lexeme,
      _ => '',
    };
  }

  /// The args class's classified fields — the component classifier ([_read]) with
  /// the child-consistency check skipped. The `validate` tri-state resolves
  /// against the **function's** component flag: `@A2uiGenFunction` carries none, so
  /// it is null — every field defaults to enabled unless its own
  /// `@A2uiGenProp(validate:)` opts out.
  List<PropFieldEntry> _readArgsFields(InterfaceElement argsClass) {
    return _read(argsClass, component: null, checkChildren: false).fields;
  }

  PropsModel _read(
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
      // A `@A2uiGenWritable()` parameter must be a plain named parameter (the
      // generated mixin supplies the getter/setter/canWrite trio), so its bad
      // spellings fail with the writable-specific message before the general
      // unsupported-form check; every other form keeps the general message.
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

    // The contract name is the required `@A2uiGenComponent(name)` value — never
    // derived from a class name. A nested model read without a component carries
    // the props class's own name.
    final String componentName = component?.name ?? propsName;
    final List<CodecRef> codecs = _annotations.readCodecsList(
      propsClass,
      'A2uiGenProps',
      className: propsName,
    );
    final Map<String, Object?>? traits = _readPropsTraits(propsClass);
    // D9: two codecs for the same type inside one level are a build error.
    CodecRegistry.validateNoDuplicateCodecs(
      codecs: codecs,
      levelName: '@A2uiGenProps',
      ownerName: propsName,
      element: propsClass,
    );
    // D9: resolve effective codecs (levels 4/3/1 here; catalog level 2 is
    // applied later by the generator when the owning catalog is known). Store
    // the winning user-provided codec (level 3/4) so emission can use it.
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
    final PropsModel model = PropsModel(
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
    );

    if (builder != null) _validator.validateBuilderSignature(builder, model);
    return model;
  }

  Map<String, Object?>? _readPropsTraits(InterfaceElement element) {
    final DartObject? value = _annotations.annotationValue(
      element,
      'A2uiGenProps',
    );
    final DartObject? traits = value?.getField('traits');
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

  // ---------------------------------------------------------------------------
  // Constructor resolution (the primary-constructor route)
  // ---------------------------------------------------------------------------

  /// The props class's primary constructor — the freezed-4.x-style
  /// `abstract class TableProps({final params}) with _$TableProps;` parameter
  /// list the model is read from. The redirecting `const factory` route is
  /// **deleted** (hard switch, no deprecation): a class with only a factory no
  /// longer reads. A private constructor on a props class is freezed's signal to
  /// `extends`; this project supports only the implements route, so such a class
  /// fails the build.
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
      throw InvalidGenerationSourceError(
        'The @A2uiGenProps class "$propsName" declares no primary constructor '
        'to read its properties from. Declare it as '
        '"abstract class $propsName({final ...}) with _\$$propsName;" — the '
        'redirecting const factory route is deleted.',
        element: propsClass,
      );
    }
    return primary;
  }

  /// The folded Dart default value of [parameter]'s default-value clause, or null
  /// when the parameter declares none. The clause is read from the declaration AST
  /// through [ElementReader] and folded with the shared constant evaluator; a
  /// default that cannot be folded reads as null.
  Object? _dartDefaultOf(FormalParameterElement parameter) {
    final AstNode? node = _reader.annotationNode(parameter);
    if (node is! FormalParameter) return null;
    final Expression? value = node.defaultClause?.value;
    if (value == null) return null;
    // The presence proof: the clause exists, so the parameter carries a Dart
    // default even when the expression cannot be folded. The classifier's
    // non-nullable-optional rule checks for the presence of a default, so a
    // sentinel distinguishes "declares a default" from "declares none"; the
    // *value* stays the fold.
    final Object? folded = evaluateExpression(value);
    if (folded != null) return folded;
    if (value is NullLiteral) return null;
    // Element-model fallback: handles enum member defaults (e.g. `Foo.bar`).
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
    // Enum member: read the single String field (wire convention).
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
}
