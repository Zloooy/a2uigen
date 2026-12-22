/// Field-kind decision for the props pipeline: classifies one constructor
/// parameter into a [PropFieldEntry] by its Dart type plus its field
/// annotations, including the structural enum-class contract and the
/// name-recognized child/action ref types. Annotation reading is
/// [AnnotationReader]'s job and declaration nodes come through [ElementReader].
library;

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/constant/value.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/nullability_suffix.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:collection/collection.dart';
import 'package:source_gen/source_gen.dart';

import 'package:a2uigen_annotation/annotations.dart'
    show CallContract, FunctionSpec;

import 'annotation_reader.dart';
import 'const_eval.dart';
import 'element_reader.dart';
import 'props_model.dart';
import 'common_schema.dart';
import 'sdk_contract.dart';

/// The reader's "declares a Dart default whose value the constant fold could
/// not compute" sentinel (see `props_reader.dart`'s `_dartDefaultOf`): proves
/// the parameter is not default-less while carrying no value, so it never
/// becomes the schema-side default nor enters the agreement check.
class DartDefaultMarker {
  /// The single const instance the reader returns.
  const DartDefaultMarker();
}

class _EnumClass {
  const _EnumClass({
    required this.name,
    required this.memberNames,
    required this.wireValues,
  });

  /// The enum class's name, e.g. `TextAlign`.
  final String name;

  /// The declared member names in declaration order.
  final List<String> memberNames;

  /// The `String` field's value folded from each member, in declaration order.
  final List<String> wireValues;
}

String _capitalize(String value) =>
    value.isEmpty ? value : value[0].toUpperCase() + value.substring(1);

/// Classifies constructor parameters of `@A2uiGenProps()` classes into
/// [PropFieldEntry] records. The [library] is the library of the class currently
/// being read; the facade sets it before reading a class.
class PropClassifier {
  /// Creates a classifier backed by [reader] for AST access and
  /// [annotations] for the field annotation data.
  PropClassifier(this._reader, this._annotations);

  /// For the AST fallback when an annotation's constant cannot be computed.
  final ElementReader _reader;

  /// Reads the field annotations the classification keys on.
  final AnnotationReader _annotations;

  /// The names of the child ref types recognized for
  /// [PropFieldKind.child]/[PropFieldKind.childList] fields.
  static const Set<String> _childRefNames = childRefNames;

  /// The names of the action ref types recognized for
  /// [PropFieldKind.action] fields.
  static const Set<String> _actionRefNames = actionRefNames;

  /// The writable wrapper type name recognized for `A2uiWritable<T>`.
  static const String _writableTypeName = 'A2uiWritable';

  /// The `package:a2ui_core` URI the ref types above are declared under. A ref
  /// type that RESOLVES is validated against this URI; an *unresolvable* type
  /// keeps the name-only route (the synthetic fixtures).
  static const String _sdkUri = sdkBarrelUri;

  /// The `package:` prefix of the SDK package, trusted by `_libraryIsTrusted`.
  static const String _sdkPackageUriPrefix = sdkPackageUriPrefix;

  /// The nested-model read the facade supplies for a field whose type is another
  /// `@A2uiGenProps()` class. Set by the facade when it is created.
  PropsModel Function(InterfaceElement nestedClass)? _readNested;

  /// Sets the nested-model read [read] the classifier calls for
  /// [PropFieldKind.nestedProps] / [PropFieldKind.arrayOfNestedProps] fields.
  set onReadNested(PropsModel Function(InterfaceElement) read) =>
      _readNested = read;

  /// The library of the class currently being read; set by the facade so the
  /// AST fallback can recover enum stand-ins beside it.
  LibraryElement? library;

  /// The [propsClass]'s constructor parameter [parameter] as a classified field.
  ///
  /// [componentValidate] is the raw `@A2uiGenComponent.validate` flag; the entry's
  /// [PropFieldEntry.validate] is the resolved tri-state (field → component →
  /// enabled, "either `false` suppresses").
  ///
  /// [dartDefault] is the parameter's Dart default value folded by the facade,
  /// or null when the parameter declares none. The Dart default is authoritative:
  /// a `@A2uiGenProp(defaultValue:)` that disagrees fails the build. A
  /// non-nullable optional parameter with neither default fails the build.
  PropFieldEntry readField(
    InterfaceElement propsClass,
    FormalParameterElement parameter, {
    bool? componentValidate,
    Object? dartDefault,
  }) {
    final DartType originalType = parameter.type;
    final bool wrapperNullable =
        originalType.nullabilitySuffix != NullabilitySuffix.none;
    final bool isWritableWrapper = _isWritableType(originalType);
    final DartType type = isWritableWrapper
        ? (_writableTypeArg(originalType) ?? originalType)
        : originalType;
    final bool nullable = isWritableWrapper
        ? wrapperNullable
        : type.nullabilitySuffix != NullabilitySuffix.none;
    final bool required = parameter.isRequired;

    final FieldAnnotations annotations = _annotations.readFieldAnnotations(
      parameter,
    );
    final PropAnnotation? prop = annotations.prop;

    // D18: the doc comment of the field parameter is the source of description.
    final String? description = _docComment(parameter);
    // D18: the Dart default is authoritative (no annotation defaultValue).
    final bool hasDartDefault = dartDefault != null;
    final bool foldedDartDefault = dartDefault is! DartDefaultMarker;
    final Object? defaultValue = foldedDartDefault ? dartDefault : null;
    if (!required && !nullable && !hasDartDefault) {
      throw InvalidGenerationSourceError(
        'The @A2uiGenProps class "${propsClass.name}" declares the non-nullable '
        'optional parameter "$parameter" with no default value: give it a Dart default.',
        element: propsClass,
      );
    }
    final bool effectiveRequired = prop?.required ?? required;
    // Verbatim passthrough options kept for now where still supported.
    final num? minimum = null;
    // minItems may come from a child-list carrier or a codec schema.
    final int? minItems =
        prop?.minItems ?? (prop?.codec?.schema['minItems'] as num?)?.toInt();
    final String? format = null;
    final List<Object?>? oneOf = prop?.oneOf;
    final String? plainType = null;
    final String? declaredType = null;
    // The resolved codegen-assert switch: field wins over component, either
    // `false` suppresses, both null → enabled.
    final bool validate =
        (prop?.validate ?? true) && (componentValidate ?? true);
    final calls = prop?.calls;
    final contract = prop?.contract;
    _validateCallWhitelist(propsClass, parameter, calls, contract);

    // D11: role carriers keep their current form and cannot be combined with
    // codec:. action/child/children are classified as their own kinds; `call` is
    // the call-carrier form (carries calls/contract).
    final bool callCarrier = calls != null || contract != null;
    if (prop?.codec != null &&
        (annotations.action ||
            annotations.child ||
            annotations.childList ||
            callCarrier)) {
      final String role = annotations.action
          ? 'action'
          : annotations.child
          ? 'child'
          : annotations.childList
          ? 'children'
          : 'call';
      throw InvalidGenerationSourceError(
        'Field "${parameter.name}" of @A2uiGenProps class "${propsClass.name}" '
        'is a $role role carrier and cannot be combined with codec: '
        '${prop!.codec!.runtimeExpression}. Remove the codec: argument; role '
        'carriers keep their current form and are not A2uiCodec instances.',
        element: propsClass,
      );
    }

    // 1. Explicit marker annotations / writable wrapper decide the kind first.
    if (isWritableWrapper || annotations.writable) {
      final ScalarType? scalar = _scalarOf(type);
      if (scalar != null) {
        return PropFieldEntry(
          name: parameter.name!,
          kind: PropFieldKind.writable,
          required: effectiveRequired,
          nullable: nullable,
          description: description,
          defaultValue: defaultValue,
          dartDefault: foldedDartDefault ? dartDefault : null,
          scalar: scalar,
          // `int` is the one number spelling with a plain-`integer` wire shape;
          // int-ness rides the entry so the field type and decoder agree with
          // the author's declared `int`. `double` rides isDouble the same way.
          isInteger: scalar == ScalarType.number && type.isDartCoreInt,
          isDouble: scalar == ScalarType.number && _isDouble(type),
          minimum: minimum,
          minItems: minItems,
          format: format,
          oneOf: oneOf,
          plainType: plainType,
          type: declaredType,
          validate: validate,
          bindable: prop?.bindable ?? false,
          calls: calls,
          contract: contract,
          codec: prop?.codec,
        );
      }
      // A writable STRUCTURAL enum class (A2UIGEN_ISSUE #4): a two-way
      // semantic control. The enum's decode/write halves live on the entry
      // (enumTypeName/enumWireValues/enumMemberNames); the decoder reads
      // through fromJson and the writer maps the member back through toJson.
      final _EnumClass? enumClass = _enumClassOf(type, propsClass, parameter);
      if (enumClass != null) {
        return PropFieldEntry(
          name: parameter.name!,
          kind: PropFieldKind.writable,
          required: effectiveRequired,
          nullable: nullable,
          description: description,
          defaultValue: defaultValue,
          dartDefault: foldedDartDefault ? dartDefault : null,
          enumTypeName: enumClass.name,
          enumWireValues: enumClass.wireValues,
          enumMemberNames: enumClass.memberNames,
          minimum: minimum,
          minItems: minItems,
          format: format,
          oneOf: oneOf,
          plainType: plainType,
          type: declaredType,
          validate: validate,
          bindable: prop?.bindable ?? false,
          calls: calls,
          contract: contract,
          codec: prop?.codec,
        );
      }
      throw unknownType(propsClass, parameter);
    }
    if (annotations.child) {
      if (!_isChildRef(type)) throw unknownType(propsClass, parameter);
      return PropFieldEntry(
        name: parameter.name!,
        kind: PropFieldKind.child,
        required: effectiveRequired,
        nullable: nullable,
        description: description,
        defaultValue: defaultValue,
        dartDefault: foldedDartDefault ? dartDefault : null,
        minimum: minimum,
        minItems: minItems,
        format: format,
        oneOf: oneOf,
        plainType: plainType,
        type: declaredType,
        validate: validate,
        bindable: prop?.bindable ?? false,
        calls: calls,
        contract: contract,
        codec: prop?.codec,
      );
    }
    if (annotations.childList) {
      if (!_isChildRefList(type)) throw unknownType(propsClass, parameter);
      return PropFieldEntry(
        name: parameter.name!,
        kind: PropFieldKind.childList,
        required: effectiveRequired,
        nullable: nullable,
        description: description,
        defaultValue: defaultValue,
        dartDefault: foldedDartDefault ? dartDefault : null,
        minimum: minimum,
        minItems: minItems,
        format: format,
        oneOf: oneOf,
        plainType: plainType,
        type: declaredType,
        validate: validate,
        bindable: prop?.bindable ?? false,
        calls: calls,
        contract: contract,
        codec: prop?.codec,
      );
    }
    if (annotations.action) {
      if (!_isActionRef(type)) throw unknownType(propsClass, parameter);
      return PropFieldEntry(
        name: parameter.name!,
        kind: PropFieldKind.action,
        required: effectiveRequired,
        nullable: nullable,
        description: description,
        defaultValue: defaultValue,
        dartDefault: foldedDartDefault ? dartDefault : null,
        minimum: minimum,
        minItems: minItems,
        format: format,
        oneOf: oneOf,
        plainType: plainType,
        type: declaredType,
        validate: validate,
        bindable: prop?.bindable ?? false,
        calls: calls,
        contract: contract,
        actionContract: annotations.actionContract,
        codec: prop?.codec,
      );
    }

    // 2. Plain Dart types classify the rest.
    final ScalarType? scalar = _scalarOf(type);
    if (scalar != null) {
      final PropFieldKind kind = switch (scalar) {
        ScalarType.string => PropFieldKind.string,
        ScalarType.number => PropFieldKind.number,
        ScalarType.boolean => PropFieldKind.boolean,
      };
      return PropFieldEntry(
        name: parameter.name!,
        kind: kind,
        required: effectiveRequired,
        nullable: nullable,
        description: description,
        defaultValue: defaultValue,
        dartDefault: foldedDartDefault ? dartDefault : null,
        scalar: scalar,
        // `int` is the one number spelling with a plain-`integer` wire shape;
        // int-ness rides the entry as a flag for emitArgs. `double` rides
        // isDouble the same way: the generated concrete class must store the
        // author's exact declared type.
        isInteger: scalar == ScalarType.number && type.isDartCoreInt,
        isDouble: scalar == ScalarType.number && _isDouble(type),
        minimum: minimum,
        minItems: minItems,
        format: format,
        oneOf: oneOf,
        plainType: plainType,
        type: declaredType,
        validate: validate,
        bindable: prop?.bindable ?? false,
        calls: calls,
        contract: contract,
        codec: prop?.codec,
      );
    }
    if (_isStringList(type)) {
      return PropFieldEntry(
        name: parameter.name!,
        kind: PropFieldKind.stringList,
        required: effectiveRequired,
        nullable: nullable,
        description: description,
        defaultValue: defaultValue,
        dartDefault: foldedDartDefault ? dartDefault : null,
        minimum: minimum,
        minItems: minItems,
        format: format,
        oneOf: oneOf,
        plainType: plainType,
        type: declaredType,
        validate: validate,
        bindable: prop?.bindable ?? false,
        calls: calls,
        contract: contract,
        codec: prop?.codec,
      );
    }
    if (_isBoolList(type)) {
      // The `and`/`or` args shape: `array` of `DynamicBoolean` items with
      // `minItems`.
      return PropFieldEntry(
        name: parameter.name!,
        kind: PropFieldKind.booleanList,
        required: effectiveRequired,
        nullable: nullable,
        description: description,
        defaultValue: defaultValue,
        dartDefault: foldedDartDefault ? dartDefault : null,
        minimum: minimum,
        minItems: minItems,
        format: format,
        oneOf: oneOf,
        plainType: plainType,
        type: declaredType,
        validate: validate,
        bindable: prop?.bindable ?? false,
        calls: calls,
        contract: contract,
        codec: prop?.codec,
      );
    }
    if (_isNumberList(type)) {
      // A number list (A2UIGEN_ISSUE #3): `List<num>`, `List<int>`, and
      // `List<double>` share the DynamicNumber wire shape; int-ness rides
      // [PropFieldEntry.isInteger] so the decoder rounds each element.
      return PropFieldEntry(
        name: parameter.name!,
        kind: PropFieldKind.numberList,
        required: effectiveRequired,
        nullable: nullable,
        description: description,
        defaultValue: defaultValue,
        dartDefault: foldedDartDefault ? dartDefault : null,
        isInteger: _isIntList(type),
        isDouble: _isDoubleList(type),
        minimum: minimum,
        minItems: minItems,
        format: format,
        oneOf: oneOf,
        plainType: plainType,
        type: declaredType,
        validate: validate,
        bindable: prop?.bindable ?? false,
        calls: calls,
        contract: contract,
        codec: prop?.codec,
      );
    }
    if (type case final InterfaceType list when _isListType(list)) {
      final DartType element = list.typeArguments.single;
      // `List<A2uiGenNodeRef>` without the marker still routes children: the ref
      // type is recognized by name.
      if (_isChildRef(element)) {
        return PropFieldEntry(
          name: parameter.name!,
          kind: PropFieldKind.childList,
          required: effectiveRequired,
          nullable: nullable,
          description: description,
          defaultValue: defaultValue,
          dartDefault: foldedDartDefault ? dartDefault : null,
          minimum: minimum,
          minItems: minItems,
          format: format,
          oneOf: oneOf,
          plainType: plainType,
          type: declaredType,
          validate: validate,
          bindable: prop?.bindable ?? false,
          calls: calls,
          contract: contract,
          codec: prop?.codec,
        );
      }
      final InterfaceElement? nestedClass = propsClassOf(element);
      if (nestedClass != null) {
        return PropFieldEntry(
          name: parameter.name!,
          kind: PropFieldKind.arrayOfNestedProps,
          required: effectiveRequired,
          nullable: nullable,
          description: description,
          defaultValue: defaultValue,
          dartDefault: foldedDartDefault ? dartDefault : null,
          nested: _readNested!(nestedClass),
          minimum: minimum,
          minItems: minItems,
          format: format,
          oneOf: oneOf,
          plainType: plainType,
          type: declaredType,
          validate: validate,
          bindable: prop?.bindable ?? false,
          calls: calls,
          contract: contract,
          codec: prop?.codec,
        );
      }
      // Fall through: an unrecognized element type is accepted as an opaque
      // custom type (e.g. List<T> generic arg or List<Foo> without
      // @A2uiGenProps) — deserialization is handled by a handwritten codec.
    }
    final InterfaceElement? nestedClass = propsClassOf(type);
    if (nestedClass != null) {
      return PropFieldEntry(
        name: parameter.name!,
        kind: PropFieldKind.nestedProps,
        required: effectiveRequired,
        nullable: nullable,
        description: description,
        defaultValue: defaultValue,
        dartDefault: foldedDartDefault ? dartDefault : null,
        nested: _readNested!(nestedClass),
        minimum: minimum,
        minItems: minItems,
        format: format,
        oneOf: oneOf,
        plainType: plainType,
        type: declaredType,
        validate: validate,
        bindable: prop?.bindable ?? false,
        calls: calls,
        contract: contract,
        codec: prop?.codec,
      );
    }

    // 3. A structurally recognized enum class — checked after the nested
    // @A2uiGenProps lookup so a props class is never mistaken for an enum.
    final _EnumClass? enumClass = _enumClassOf(type, propsClass, parameter);
    if (enumClass != null) {
      return PropFieldEntry(
        name: parameter.name!,
        kind: PropFieldKind.enumerated,
        required: effectiveRequired,
        nullable: nullable,
        description: description,
        defaultValue: defaultValue,
        dartDefault: foldedDartDefault ? dartDefault : null,
        enumTypeName: enumClass.name,
        enumWireValues: enumClass.wireValues,
        enumMemberNames: enumClass.memberNames,
        minimum: minimum,
        minItems: minItems,
        format: format,
        oneOf: oneOf,
        plainType: plainType,
        type: declaredType,
        validate: validate,
        bindable: prop?.bindable ?? false,
        calls: calls,
        contract: contract,
        codec: prop?.codec,
      );
    }
    // 4. The untyped carriers, decided by the declared type's name
    // (structural): a nullable `Object?` is the bare `any` shape, a
    // non-nullable `Object` the `DynamicValue` union. Only the function args
    // classes declare one.
    if (_isNamedRef(type, const <String>{'Object'})) {
      return PropFieldEntry(
        name: parameter.name!,
        kind: nullable ? PropFieldKind.any : PropFieldKind.dynamicValue,
        required: effectiveRequired,
        nullable: nullable,
        description: description,
        defaultValue: defaultValue,
        dartDefault: foldedDartDefault ? dartDefault : null,
        minimum: minimum,
        minItems: minItems,
        format: format,
        oneOf: oneOf,
        plainType: plainType,
        type: declaredType,
        validate: validate,
        bindable: prop?.bindable ?? false,
        calls: calls,
        contract: contract,
        codec: prop?.codec,
      );
    }

    // 5. Opaque/custom type: a generic type argument (e.g. `T`), an
    // unresolved/invalid type, or any class not annotated with @A2uiGenProps.
    // Deserialization is handled by a handwritten codec, so the generator must
    // not restrict these types. Keep rejecting known SDK ref-name impostors
    // (same name as a child/action ref but declared outside the trusted SDK).
    if (_isKnownRefNameImpostor(type)) {
      throw unknownType(propsClass, parameter);
    }
    final String display = type.getDisplayString();
    final String customTypeName = display.endsWith('?')
        ? display.substring(0, display.length - 1)
        : display;
    return PropFieldEntry(
      name: parameter.name!,
      kind: nullable ? PropFieldKind.any : PropFieldKind.dynamicValue,
      required: effectiveRequired,
      nullable: nullable,
      description: description,
      defaultValue: defaultValue,
      dartDefault: foldedDartDefault ? dartDefault : null,
      minimum: minimum,
      minItems: minItems,
      format: format,
      oneOf: oneOf,
      plainType: plainType,
      type: declaredType,
      validate: validate,
      bindable: prop?.bindable ?? false,
      calls: calls,
      contract: contract,
      codec: prop?.codec,
      customDartTypeName: customTypeName,
    );
  }

  /// Whether the parameter is a **plain** primary-constructor property
  /// parameter: a `final` (or implicitly final) typed parameter that declares
  /// no field formal. The facade rejects the other spellings.
  bool isPlainPropertyParameter(FormalParameterElement parameter) {
    if (parameter.isPositional) return false;
    final AstNode? node = _reader.annotationNode(parameter);
    if (node is! FormalParameter) return false;
    // Field formals (`this.x` / `super.x`) are rejected.
    if (node is FieldFormalParameter) return false;
    if (node is SuperFormalParameter) return false;
    // A `@A2uiGenWritable()` parameter is a PLAIN named parameter — no keyword
    // at all (the generated mixin supplies the getter/setter/canWrite trio),
    // so it is plain without the `final` keyword the other props require.
    if (_annotations.readFieldAnnotations(parameter).writable) return true;
    // A `var`/`const` parameter is not the `final` spelling this project
    // accepts; the keyword is read from the AST because the element model
    // reports induced semantics.
    return node.finalKeyword != null;
  }

  /// Whether the parameter carries `@A2uiGenWritable()` in a **rejected** form: a
  /// field formal (`this.x` / `super.x`) or a `final`/`var`/`const` keyword.
  /// A writable parameter must be a plain named parameter — the generated
  /// mixin supplies the getter, the setter, and `canWrite<Name>`. The facade
  /// asks this before throwing the general unsupported-form message so the
  /// writable spelling gets its dedicated message. The keyword is read from
  /// the AST because the element model reports induced semantics.
  bool writableParameterFormFailure(FormalParameterElement parameter) {
    if (parameter.isPositional) return false;
    if (!_annotations.readFieldAnnotations(parameter).writable) return false;
    final AstNode? node = _reader.annotationNode(parameter);
    if (node is! FormalParameter) return false;
    return node is FieldFormalParameter ||
        node is SuperFormalParameter ||
        node.finalKeyword != null ||
        node.varKeyword != null ||
        node.constKeyword != null;
  }

  /// Fails the build with the writable-spelling message for the rejected
  /// writable-carrier parameter [parameter] of [propsClass].
  void checkWritableParameterForm(
    InterfaceElement propsClass,
    FormalParameterElement parameter,
  ) {
    throw InvalidGenerationSourceError(
      'The @A2uiGenProps class "${propsClass.name}" declares the parameter '
      '"${parameter.name}" with writable: A2uiWritable() but not as a plain named '
      'parameter: a writable: A2uiWritable() parameter must be declared without the '
      'final, var or const keyword and without a this./super. prefix, '
      'because the generated mixin supplies the getter, the setter, and '
      'canWrite${_capitalize(parameter.name ?? '')}.',
      element: propsClass,
    );
  }

  void _validateCallWhitelist(
    InterfaceElement propsClass,
    FormalParameterElement parameter,
    List<FunctionSpec>? calls,
    CallContract? contract,
  ) {
    final String fieldName = parameter.name!;
    final String propsName = propsClass.name!;
    // New API: call whitelist may be expressed via A2uiSchema.functionCall variants.
    // If no explicit calls list is present, allow contract-only call role (variants
    // are validated by annotation reader/schema layer).
    if (contract != null && contract.allowCall && calls == null) {
      return;
    }
    if (calls == null) {
      // Neither declared (or a non-call contract with no calls) — nothing to
      // validate. A present non-call-allowing contract with no calls is
      // unusual but not the silent-drop case this guard targets.
      return;
    }
    if (calls.isEmpty) {
      throw InvalidGenerationSourceError(
        'Field "$fieldName" of @A2uiGenProps class "$propsName" declares an '
        'empty calls: list: a @call whitelist must name at least one '
        'FunctionSpec, or omit calls: entirely.',
        element: propsClass,
      );
    }
    if (contract == null) {
      throw InvalidGenerationSourceError(
        'Field "$fieldName" of @A2uiGenProps class "$propsName" declares '
        'calls: but no contract: a @call whitelist requires an explicit '
        'CallContract (for example CallContract.callOnly).',
        element: propsClass,
      );
    }
    if (!contract.allowCall) {
      throw InvalidGenerationSourceError(
        'Field "$fieldName" of @A2uiGenProps class "$propsName" declares '
        'calls: but its contract forbids @call values (allowCall is false): '
        'use a CallContract that allows calls.',
        element: propsClass,
      );
    }
    final Set<String> seen = <String>{};
    for (final FunctionSpec spec in calls) {
      if (spec.allowedCallers == AllowedCallers.rendererOnly) {
        throw InvalidGenerationSourceError(
          'Field "$fieldName" of @A2uiGenProps class "$propsName" declares '
          'FunctionSpec "${spec.name}" in calls: but its allowedCallers is '
          'rendererOnly, which is not allowed for a model-authored call prop '
          '(rendererOnly functions may only be invoked by the renderer).',
          element: propsClass,
        );
      }
      if (!seen.add(spec.name)) {
        throw InvalidGenerationSourceError(
          'Field "$fieldName" of @A2uiGenProps class "$propsName" declares '
          'duplicate @call name "${spec.name}" in calls: each whitelisted '
          'function name must appear only once.',
          element: propsClass,
        );
      }
    }
  }

  InvalidGenerationSourceError unknownType(
    InterfaceElement propsClass,
    FormalParameterElement parameter,
  ) {
    return InvalidGenerationSourceError(
      'Field "${parameter.name}" of @A2uiGenProps class "${propsClass.name}" has '
      'unsupported type "${parameter.type}". Use a plain scalar (String, num, '
      'int, double, bool), List<String>, List<num>/List<int>/List<double>, '
      'List<bool>, an enum class with a String toJson()/static T? '
      'fromJson(String?) pair, a '
      '@A2uiGenWritable/@A2uiGenChild/@A2uiGenChildList/@A2uiGenAction-annotated field, '
      'another @A2uiGenProps class (or List<ThatClass>) for a nested object, or '
      'Object?/Object for an untyped (any) or DynamicValue argument.',
      element: propsClass,
    );
  }

  // ---------------------------------------------------------------------------
  // Enum class recognition (structural — there is no enum annotation)
  // ---------------------------------------------------------------------------

  /// The [type] as a recognized A2UI enum class, or null when it is not an
  /// enum at all (the caller then routes to [unknownType]).
  ///
  /// Cross-file / imported enums resolve through `InterfaceType.element` (the
  /// analyzer resolves the type through the host library's imports and part
  /// files — the part-file test proves it); [_declaredClass] is the recovery
  /// route for a stand-in whose type element does not resolve to an
  /// [EnumElement].
  ///
  /// Recognition is structural — no annotation marks an A2UI enum. A Dart
  /// `enum` qualifies when it declares, in this order of checking:
  ///
  /// 1. a `const` constructor (every constant foldable);
  /// 2. exactly one non-synthetic instance `String` field (conventionally
  ///    `wire`) that every member initializes through that constructor — the
  ///    analyzer can only fold *constants*, so this field is what carries the
  ///    ordered wire values;
  /// 3. `toJson()` returning `String` (matched by name and return type, body
  ///    not inspected);
  /// 4. `static <EnumType>? fromJson(String? value)` — the generated decoder
  ///    calls it.
  ///
  /// An enum that fails any step fails the build with
  /// [InvalidGenerationSourceError] naming the enum, the field, and the props
  /// class, and never yields an empty wire-value list.
  _EnumClass? _enumClassOf(
    DartType type,
    InterfaceElement propsClass,
    FormalParameterElement parameter,
  ) {
    if (type is! InterfaceType) return null;
    InterfaceElement element = type.element;
    if (element is! EnumElement) {
      // An unresolved stand-in: the type's element is not an enum (e.g. a
      // synthetic source where the enum declaration is missing, so the
      // analyzer resolves the name to a plain class). Recover the declared
      // enum through the library and its imports/exports before giving up.
      final InterfaceElement? recovered = _annotations.declaredClass(
        element.name ?? '',
      );
      if (recovered is! EnumElement) return null;
      element = recovered;
    }
    final EnumElement enumClass = element;

    InvalidGenerationSourceError contract(String missing) {
      return InvalidGenerationSourceError(
        'Enum "${enumClass.name}" used by field "${parameter.name}" of '
        '@A2uiGenProps class "${propsClass.name}" must declare a const '
        'constructor, one String field, `String toJson()`, and '
        'static ${enumClass.name}? fromJson(String?). Missing: $missing.',
        element: propsClass,
      );
    }

    // 1. A const constructor — without it the constants are not foldable.
    // The analyzer's `isConst` fragment can report true for an enum's declared
    // constructor regardless of the source `const` keyword, so read the
    // declared node's `constModifier` token, which reflects the source.
    final ConstructorElement? constructor = enumClass.unnamedConstructor;
    if (constructor == null || !_constructorIsConst(constructor)) {
      throw contract('the const constructor');
    }

    // 2. Exactly one non-synthetic instance String field, and every member
    // initializes it (an initializer at declaration is a shared constant, not
    // a per-member wire spelling, so it does not fold).
    final List<FieldElement> stringFields = enumClass.fields
        .where(
          (FieldElement field) =>
              !field.isStatic &&
              !field.isEnumConstant &&
              !field.isOriginEnumValues &&
              field.isOriginDeclaration &&
              field.type.isDartCoreString,
        )
        .toList();
    if (stringFields.length != 1) {
      throw contract('the single String field every member initializes');
    }
    final FieldElement wireField = stringFields.single;
    if (wireField.hasInitializer) {
      throw contract(
        'the String field "${wireField.name}" initialized by the const '
        'constructor (not by a declaration initializer)',
      );
    }

    // 3. `String toJson()` — matched by name and return type only.
    final MethodElement? toJson = enumClass.getMethod('toJson');
    if (toJson == null ||
        toJson.isStatic ||
        !toJson.returnType.isDartCoreString) {
      throw contract('String toJson()');
    }

    // 4. `static <EnumType>? fromJson(String? value)` — the decoder contract.
    final MethodElement? fromJson = enumClass.getMethod('fromJson');
    if (fromJson == null ||
        !fromJson.isStatic ||
        fromJson.formalParameters.length != 1 ||
        !fromJson.formalParameters.single.type.isDartCoreString ||
        fromJson.formalParameters.single.type.nullabilitySuffix !=
            NullabilitySuffix.question ||
        fromJson.returnType is! InterfaceType ||
        (fromJson.returnType as InterfaceType).element != enumClass ||
        fromJson.returnType.nullabilitySuffix != NullabilitySuffix.question) {
      throw contract('static ${enumClass.name}? fromJson(String?)');
    }

    // Fold the wire values: the String field read off each constant's
    // computed value, in declaration order. When the constants cannot be
    // computed through the element model — the unresolved-stand-in case (a
    // synthetic enum in a test source string) — fall back to reading the
    // declaration AST, the same route [_hasAnnotationAst] takes for
    // annotation stand-ins.
    final _EnumClass? folded = _foldWireValues(enumClass, wireField, contract);
    return folded ?? _enumClassFromAst(enumClass, contract);
  }

  /// The [enumClass]'s member names and wire values folded from the element
  /// model, or null when a constant's value cannot be computed (the caller
  /// then routes to the AST fallback).
  ///
  /// Throws [contract] when a constant is foldable but its wire field is not a
  /// `String` — a foldable-but-wrong shape is a contract violation, not a
  /// stand-in.
  _EnumClass? _foldWireValues(
    EnumElement enumClass,
    FieldElement wireField,
    InvalidGenerationSourceError Function(String) contract,
  ) {
    final List<String> memberNames = <String>[];
    final List<String> wireValues = <String>[];
    for (final FieldElement constant in enumClass.constants) {
      final DartObject? value = constant.computeConstantValue();
      if (value == null) return null; // Stand-in: the AST fallback reads it.
      final DartObject? wire = value.getField(wireField.name!);
      if (wire == null) {
        throw contract('a foldable String value for member "${constant.name}"');
      }
      final String? wireString = wire.toStringValue();
      if (wireString == null) {
        throw contract('a foldable String value for member "${constant.name}"');
      }
      memberNames.add(constant.name!);
      wireValues.add(wireString);
    }
    return _EnumClass(
      name: enumClass.name!,
      memberNames: memberNames,
      wireValues: wireValues,
    );
  }

  /// The AST fallback for the unresolved-stand-in case:
  /// an enum whose constants cannot be computed through the element model is
  /// read from its parsed [EnumDeclaration] — each constant's name plus its
  /// first foldable `String` constructor argument as the wire value, in
  /// declaration order.
  ///
  /// The element-model contract checks (1-4 in [_enumClassOf]) already ran
  /// before this route is reached; the AST re-checks of the const constructor,
  /// the single `String` field, `toJson`, and `fromJson` are defensive, for a
  /// stand-in whose element model is too incomplete to trust. Mirrors the old
  /// `_enumValuesOfAst` shape (the annotation-argument helpers are reused for
  /// constructor arguments).
  ///
  /// Real hosts fold through the element model; this route exists for
  /// synthetic/test sources and is not exercised by a test.
  _EnumClass _enumClassFromAst(
    EnumElement enumClass,
    InvalidGenerationSourceError Function(String) contract,
  ) {
    final AstNode? node = _reader.declarationNode(enumClass);
    if (node is! EnumDeclaration) {
      throw contract('a parseable enum declaration to read from the AST');
    }

    // 1. A `const` constructor declaration.
    final bool hasConstConstructor = node.body.members
        .whereType<ConstructorDeclaration>()
        .any((ConstructorDeclaration member) => member.constKeyword != null);
    if (!hasConstConstructor) throw contract('the const constructor');

    // 2. Exactly one instance `String` field declaration (in an enum the only
    // synthetic fields — the constants and `values` — are static, so
    // `!isStatic` excludes them).
    final List<FieldDeclaration> stringFields = node.body.members
        .whereType<FieldDeclaration>()
        .where(
          (FieldDeclaration member) =>
              !member.isStatic &&
              (member.fields.type as NamedType?)?.name.lexeme == 'String' &&
              member.fields.variables.length == 1,
        )
        .toList();
    if (stringFields.length != 1) {
      throw contract('the single String field every member initializes');
    }
    final String fieldName =
        stringFields.single.fields.variables.single.name.lexeme;

    // 3. An instance `toJson` method (shape checked on the element model when
    // the model resolved; here the declaration's presence is all the AST
    // gives).
    final bool hasToJson = node.body.members.whereType<MethodDeclaration>().any(
      (MethodDeclaration member) =>
          !member.isStatic && member.name.lexeme == 'toJson',
    );
    if (!hasToJson) throw contract('String toJson()');

    // 4. A static `fromJson` method.
    final bool hasFromJson = node.body.members
        .whereType<MethodDeclaration>()
        .any(
          (MethodDeclaration member) =>
              member.isStatic && member.name.lexeme == 'fromJson',
        );
    if (!hasFromJson) {
      throw contract('static ${enumClass.name}? fromJson(String?)');
    }

    // Members in declaration order: the name plus the first StringLiteral
    // constructor argument as the wire value (the old `_enumValuesOfAst`
    // route, reused through the annotation-argument helpers). Constants live
    // in the body's `constants` list, members in `members`.
    final List<String> memberNames = <String>[];
    final List<String> wireValues = <String>[];
    for (final EnumConstantDeclaration constant in node.body.constants) {
      final String name = constant.name.lexeme;
      final String? wire = constant.arguments?.argumentList.arguments
          .map(
            (Argument argument) =>
                evaluateExpression(argument.argumentExpression),
          )
          .whereType<String>()
          .firstOrNull;
      if (wire == null) {
        throw contract(
          'a foldable String value for member "$name" '
          'declared as $fieldName: \'...\'',
        );
      }
      memberNames.add(name);
      wireValues.add(wire);
    }
    if (memberNames.isEmpty) {
      throw contract('at least one member with a String wire value');
    }
    return _EnumClass(
      name: enumClass.name!,
      memberNames: memberNames,
      wireValues: wireValues,
    );
  }

  /// Whether [constructor] is declared `const` in source.
  ///
  /// The analyzer's `ConstructorElement.isConst` fragment can report `true`
  /// for an enum's declared constructor regardless of the source `const`
  /// keyword (enum constants are always constant-evaluable), so read the
  /// declared [ConstructorDeclaration]'s `constModifier` token instead. Falls
  /// back to the element flag when the node is unavailable.
  bool _constructorIsConst(ConstructorElement constructor) {
    final AstNode? node = _reader.declarationNode(constructor);
    if (node is ConstructorDeclaration) {
      return node.constKeyword != null;
    }
    return constructor.isConst;
  }

  // ---------------------------------------------------------------------------
  // Type recognition (by name, so synthetic stand-ins resolve)
  // ---------------------------------------------------------------------------

  ScalarType? _scalarOf(DartType type) {
    if (_isBool(type)) return ScalarType.boolean;
    if (_isString(type)) return ScalarType.string;
    if (_isNum(type)) return ScalarType.number;
    return null;
  }

  /// The doc comment of [parameter], stripped of `///` markers, or null when
  /// absent/empty. D18: this is the source of a property's `description`.
  static String? _docComment(FormalParameterElement parameter) {
    String? raw = parameter.documentationComment;
    // Field formal parameters sometimes carry the doc on the backing field.
    if ((raw == null || raw.isEmpty) &&
        parameter is FieldFormalParameterElement) {
      final FieldElement? field = parameter.field;
      raw = field?.documentationComment;
    }
    if (raw == null) return null;
    // Preserve line breaks so multiline schema descriptions round-trip (the
    // emitter writes one `///` line per source line). Trim trailing whitespace
    // per line and drop a single leading space after `///` when present.
    final List<String> lines = raw
        .split('\n')
        .map((String line) => line.trimLeft())
        .map((String line) => line.startsWith('///') ? line.substring(3) : line)
        .map((String line) {
          final String trimmed = line.trimRight();
          return trimmed.startsWith(' ') ? trimmed.substring(1) : trimmed;
        })
        .toList();
    // Trim leading/trailing empty lines.
    while (lines.isNotEmpty && lines.first.isEmpty) {
      lines.removeAt(0);
    }
    while (lines.isNotEmpty && lines.last.isEmpty) {
      lines.removeLast();
    }
    final String text = lines.join('\n');
    return text.isEmpty ? null : text;
  }

  bool _isString(DartType type) => type.isDartCoreString;

  bool _isBool(DartType type) => type.isDartCoreBool;

  bool _isNum(DartType type) =>
      type.isDartCoreInt || type.isDartCoreDouble || type.isDartCoreNum;

  bool _isStringList(DartType type) {
    if (type case final InterfaceType list when _isListType(list)) {
      final DartType element = list.typeArguments.single;
      return _isString(element);
    }
    return false;
  }

  bool _isBoolList(DartType type) {
    if (type case final InterfaceType list when _isListType(list)) {
      final DartType element = list.typeArguments.single;
      return _isBool(element);
    }
    return false;
  }

  bool _isNumberList(DartType type) {
    if (type case final InterfaceType list when _isListType(list)) {
      final DartType element = list.typeArguments.single;
      return _isNum(element);
    }
    return false;
  }

  bool _isIntList(DartType type) {
    if (type case final InterfaceType list when _isListType(list)) {
      return list.typeArguments.single.isDartCoreInt;
    }
    return false;
  }

  bool _isDouble(DartType type) => type.isDartCoreDouble;

  bool _isDoubleList(DartType type) {
    if (type case final InterfaceType list when _isListType(list)) {
      return list.typeArguments.single.isDartCoreDouble;
    }
    return false;
  }

  bool _isListType(InterfaceType type) =>
      type.isDartCoreList && type.typeArguments.length == 1;

  bool _isChildRef(DartType type) => _isNamedRef(type, _childRefNames);

  bool _isChildRefList(DartType type) {
    if (type case final InterfaceType list when _isListType(list)) {
      return _isChildRef(list.typeArguments.single);
    }
    return false;
  }

  bool _isActionRef(DartType type) => _isNamedRef(type, _actionRefNames);

  /// Whether [type] is `A2uiWritable<T>` / `A2uiWritable<T>?`.
  bool _isWritableType(DartType type) {
    if (type case final InterfaceType interface) {
      return interface.element.name == _writableTypeName;
    }
    return false;
  }

  /// The `T` of `A2uiWritable<T>`, or null.
  DartType? _writableTypeArg(DartType type) {
    if (type case final InterfaceType interface) {
      if (interface.element.name != _writableTypeName) return null;
      if (interface.typeArguments.isEmpty) return null;
      return interface.typeArguments.first;
    }
    return null;
  }

  bool _isNamedRef(DartType type, Set<String> names) {
    if (type case final InterfaceType interface) {
      final InterfaceElement element = interface.element;
      final String? name = element.name;
      if (name == null || !names.contains(name)) return false;
      return _libraryIsTrusted(element);
    }
    // A typedef'd action ref (`NodeAction` is the SDK's `typedef ... =
    // Future<void> Function([...])`) reaches the classifier as a `FunctionType`
    // whose `element` is `null`; recover the typedef's declared name through
    // `alias` so it is recognized by name like a plain ref class.
    if (type case final FunctionType function) {
      final String? aliasName = function.alias?.element.name;
      if (aliasName == null || !names.contains(aliasName)) return false;
      return _libraryIsTrusted(function.alias!.element);
    }
    return false;
  }

  /// A type whose name matches a known SDK ref name but whose declaring library
  /// is not trusted — i.e. a host-declared impostor. Such a type must not be
  /// silently accepted as an opaque custom field.
  bool _isKnownRefNameImpostor(DartType type) {
    final Set<String> refNames = <String>{
      ..._childRefNames,
      ..._actionRefNames,
    };
    if (type case final InterfaceType interface) {
      final InterfaceElement element = interface.element;
      final String? name = element.name;
      if (name == null || !refNames.contains(name)) return false;
      return !_libraryIsTrusted(element);
    }
    if (type case final FunctionType function) {
      final String? aliasName = function.alias?.element.name;
      if (aliasName == null || !refNames.contains(aliasName)) return false;
      return !_libraryIsTrusted(function.alias!.element);
    }
    return false;
  }

  /// Whether [element]'s declaring library is one the name-recognized SDK ref
  /// types may come from.
  ///
  /// The honest spelling (`ComponentNode`, `NodeAction`) is `package:a2ui_core`
  /// — but the SDK declares them in its `src/` libraries and re-exports them
  /// through the `a2ui_core.dart` barrel, so the element's declaring URI is for
  /// example `package:a2ui_core/src/core/metadata.dart`, not the barrel. Any
  /// library under the `package:a2ui_core/` package is therefore trusted; a
  /// ref type that resolves outside it (a host-declared same-named class in the
  /// app's own package, or any other package) is an impostor and is not
  /// recognized. A type that does not resolve at all — the synthetic-stand-in
  /// case, whose library URI is a temp path — keeps the name/AST-lexeme
  /// fallback, which is what the fixtures rely on.
  ///
  /// The one non-SDK exception is `dart:core`'s `Object`: the untyped carriers
  /// (`Object?` → `any`, `Object` → `DynamicValue`) are spelled with it in real
  /// apps, and `dart:core` cannot be shadowed by an app-declared library, so
  /// the impostor route the check exists to block does not apply to it.
  bool _libraryIsTrusted(Element element) {
    final Uri? uri;
    try {
      uri = element.library?.uri;
    } on Object {
      return true; // Unresolvable: the name fallback owns it.
    }
    if (uri == null) return true;
    final String rendered = uri.toString();
    // A synthetic/stand-in library (the analyzer's `synthetic:` scheme, or a
    // test harness that lays the source out under a temp directory): the
    // fixtures declare the SDK shells in the host library itself, so the URI
    // cannot confirm the SDK and the name route is the only one available.
    if (rendered.startsWith('synthetic:') || rendered.startsWith('file:/')) {
      return true;
    }
    if (rendered == 'dart:core') return true;
    return rendered == _sdkUri || rendered.startsWith(_sdkPackageUriPrefix);
  }

  /// The [InterfaceElement] [type] names when it is an `@A2uiGenProps()` class;
  /// null otherwise.
  ///
  /// The marker sits on the class itself: the hard switch deleted the
  /// redirecting-`const factory` route, so the redirect target is no longer
  /// consulted.
  InterfaceElement? propsClassOf(DartType type) {
    if (type case final InterfaceType interface) {
      final InterfaceElement element = interface.element;
      if (_annotations.hasAnnotationNamed(element, 'A2uiGenProps')) {
        return element;
      }
    }
    return null;
  }
}
