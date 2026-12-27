/// Codec resolution for the props pipeline (D9/D10/D11).
///
/// Resolves the codec of every field over the four registration levels, matches
/// codecs to declared types, and reports the four D9 errors. This step does not
/// change emitted output; it validates and reserves the generated codec names.
library;

import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/nullability_suffix.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:source_gen/source_gen.dart';

import 'props_model.dart';
import 'common_schema.dart' show ScalarType;

/// The kind of a resolved codec binding.
enum ResolvedCodecKind {
  /// A shipped leaf codec constant from `package:a2uigen_annotation`.
  shippedLeaf,

  /// A role carrier (action/child/children/call) kept in its current form; not
  /// an `A2uiCodec` instance.
  roleCarrier,

  /// A generated codec constant for a structural enum or nested `@A2uiGenProps`
  /// class, named `<lowerCamelTypeName>Codec` (D11).
  generated,

  /// A user/annotation-provided [CodecRef] (shipped, user leaf, wrapper, or
  /// generated ref) selected by the D9 levels.
  provided,
}

/// The resolved codec decision for one field.
class ResolvedCodec {
  /// Creates a resolved codec.
  const ResolvedCodec({
    required this.kind,
    this.codec,
    this.typeKey,
    this.elementTypeKey,
    this.isArrayAssembly = false,
  });

  /// How the codec was resolved.
  final ResolvedCodecKind kind;

  /// The selected codec ref, when [kind] is [ResolvedCodecKind.provided] or a
  /// shipped leaf represented as a ref-like binding is not needed.
  final CodecRef? codec;

  /// The non-nullable type key the codec was matched against (the field type,
  /// or the list type for a leaf list codec).
  final String? typeKey;

  /// For array assembly (`List<T>`), the element type key `T` looked up (D10).
  final String? elementTypeKey;

  /// Whether the generator assembles the array schema/decoding per element
  /// (D10: `List<T>` looked up for `T`).
  final bool isArrayAssembly;
}

/// Resolves codecs over the four D9 registration levels.
class CodecRegistry {
  CodecRegistry._({required this._shipped});

  /// The shipped codec registry (D9 level 1).
  factory CodecRegistry.shipped() {
    return CodecRegistry._(shipped: _shippedBindings());
  }

  final Map<String, _CodecBinding> _shipped;

  /// The reserved name of the generated codec constant for a type named
  /// [typeName] (D11): `<lowerCamelTypeName>Codec`.
  static String generatedCodecName(String typeName) {
    if (typeName.isEmpty) return 'codec';
    return '${_lowerCamel(typeName)}Codec';
  }

  static String _lowerCamel(String name) {
    if (name.isEmpty) return name;
    return name[0].toLowerCase() + name.substring(1);
  }

  /// The non-nullable display string of [type], used as the D10 match key.
  static String typeKeyOf(DartType type) {
    return type.getDisplayString().replaceAll('?', '');
  }

  /// The non-nullable display string of [type] with nullability removed from the
  /// type itself (not from nested arguments).
  static String nonNullableTypeKey(DartType type) {
    if (type.nullabilitySuffix == NullabilitySuffix.none) {
      return type.getDisplayString();
    }
    // getDisplayString() includes `?` for nullable types; remove only the
    // trailing nullability marker for the top-level type.
    final String display = type.getDisplayString();
    if (display.endsWith('?')) return display.substring(0, display.length - 1);
    return display;
  }

  /// Best-effort declared type key for [field], used when a [DartType] is not
  /// available (e.g. generator-side cross-catalog checks). Structural, not name
  /// manipulation.
  static String typeKeyOfField(PropFieldEntry field) {
    final String? custom = field.customDartTypeName;
    if (custom != null) return custom;
    return switch (field.kind) {
      PropFieldKind.string => 'String',
      PropFieldKind.number when field.isInteger => 'int',
      PropFieldKind.number when field.isDouble => 'double',
      PropFieldKind.number => 'num',
      PropFieldKind.boolean => 'bool',
      PropFieldKind.stringList => 'List<String>',
      PropFieldKind.booleanList => 'List<bool>',
      PropFieldKind.numberList when field.isInteger => 'List<int>',
      PropFieldKind.numberList when field.isDouble => 'List<double>',
      PropFieldKind.numberList => 'List<num>',
      PropFieldKind.any => 'Object?',
      PropFieldKind.dynamicValue => 'Object',
      PropFieldKind.enumerated => field.enumTypeName ?? 'String',
      PropFieldKind.nestedProps => field.nested?.propsClassName ?? 'Object',
      PropFieldKind.arrayOfNestedProps =>
        'List<${field.nested?.propsClassName ?? 'Object'}>',
      PropFieldKind.child => 'A2uiGenNodeRef',
      PropFieldKind.childList => 'List<A2uiGenNodeRef>',
      PropFieldKind.action => 'A2uiActionRef',
      PropFieldKind.writable when field.enumTypeName != null =>
        field.enumTypeName!,
      PropFieldKind.writable when field.scalar == ScalarType.string => 'String',
      PropFieldKind.writable when field.scalar == ScalarType.boolean => 'bool',
      PropFieldKind.writable
          when field.scalar == ScalarType.number && field.isInteger =>
        'int',
      PropFieldKind.writable
          when field.scalar == ScalarType.number && field.isDouble =>
        'double',
      PropFieldKind.writable => 'num',
    };
  }

  /// Returns the element type of [type] when it is a `List<T>`, else null.
  static DartType? listElementTypeOf(DartType type) {
    if (type is! InterfaceType) return null;
    if (!type.isDartCoreList) return null;
    if (type.typeArguments.length != 1) return null;
    return type.typeArguments.single;
  }

  /// Returns the element type key of a `List<T>` type key, else null.
  static String? listElementTypeKeyOf(String typeKey) {
    if (!typeKey.startsWith('List<') || !typeKey.endsWith('>')) return null;
    final String inner = typeKey.substring(5, typeKey.length - 1);
    return inner.isEmpty ? null : inner;
  }

  /// Reports D9 "two codecs for the same type inside one level" for [codecs].
  static void checkDuplicateCodecsInLevel({
    required List<CodecRef> codecs,
    required String levelName,
    required String ownerName,
    required Element element,
  }) {
    final Map<String, CodecRef> seen = <String, CodecRef>{};
    for (final CodecRef codec in codecs) {
      final String key = codec.typeArgument.replaceAll('?', '');
      final CodecRef? previous = seen[key];
      if (previous != null) {
        throw InvalidGenerationSourceError(
          'The $levelName "$ownerName" registers two codecs for the same type '
          '"$key": ${previous.runtimeExpression} and ${codec.runtimeExpression}. '
          'Keep only one codec for each type in a single registration level.',
          element: element,
        );
      }
      seen[key] = codec;
    }
  }

  /// Resolves the codec for [field] of [propsClassName].
  ///
  /// [catalogCodecs] is D9 level 2, [propsCodecs] level 3, [field.codec] level
  /// 4. [dartType] is the field's declared Dart type (used for D10 matching).
  ///
  /// Throws the D9 missing-codec error when no codec resolves. Throws the D11
  /// "cannot be combined with codec:" error when a role carrier declares a codec.
  ResolvedCodec resolveField({
    required PropFieldEntry field,
    required DartType dartType,
    required String propsClassName,
    required Element element,
    List<CodecRef> catalogCodecs = const <CodecRef>[],
    List<CodecRef> propsCodecs = const <CodecRef>[],
    String? catalogName,
  }) {
    return resolveFieldByTypeKey(
      field: field,
      typeKey: nonNullableTypeKey(dartType),
      listElementTypeKey: () {
        final DartType? elementType = listElementTypeOf(dartType);
        return elementType == null ? null : nonNullableTypeKey(elementType);
      }(),
      propsClassName: propsClassName,
      element: element,
      catalogCodecs: catalogCodecs,
      propsCodecs: propsCodecs,
      catalogName: catalogName,
    );
  }

  /// Resolves the codec for [field] using a precomputed [typeKey] (D10).
  ///
  /// This is the string-keyed form of [resolveField], used when no [DartType] is
  /// available. [listElementTypeKey] is the `T` of `List<T>` when applicable.
  ResolvedCodec resolveFieldByTypeKey({
    required PropFieldEntry field,
    required String typeKey,
    String? listElementTypeKey,
    required String propsClassName,
    required Element element,
    List<CodecRef> catalogCodecs = const <CodecRef>[],
    List<CodecRef> propsCodecs = const <CodecRef>[],
    String? catalogName,
  }) {
    if (isRoleCarrierKind(field.kind)) {
      if (field.codec != null) {
        throw InvalidGenerationSourceError(
          'Field "${field.name}" of @A2uiGenProps class "$propsClassName" is a '
          '${_roleCarrierLabel(field)} (a role carrier) and cannot be '
          'combined with codec: ${field.codec!.runtimeExpression}. Remove the '
          'codec: argument; role carriers keep their current form and are not '
          'A2uiCodec instances.',
          element: element,
        );
      }
      return ResolvedCodec(
        kind: ResolvedCodecKind.roleCarrier,
        typeKey: typeKey,
      );
    }
    if (_isCallCarrier(field) && field.codec == null) {
      return ResolvedCodec(
        kind: ResolvedCodecKind.roleCarrier,
        typeKey: typeKey,
      );
    }

    final String directKey = typeKey;
    final String? elementKey =
        listElementTypeKey ?? listElementTypeKeyOf(directKey);

    // D10: shipped list codecs are leaves and match List<String> etc. directly.
    // So try direct match first.
    final _LookupResult? direct = _lookup(
      typeKey: directKey,
      catalogCodecs: catalogCodecs,
      propsCodecs: propsCodecs,
      fieldCodec: field.codec,
    );
    if (direct != null) {
      return ResolvedCodec(
        kind: direct.kind,
        codec: direct.codec,
        typeKey: directKey,
      );
    }

    // D10: For List<T> look up codec for T and assemble the array.
    if (elementKey != null) {
      final _LookupResult? element = _lookup(
        typeKey: elementKey,
        catalogCodecs: catalogCodecs,
        propsCodecs: propsCodecs,
        fieldCodec: null, // field-level codec applies to the whole property type (level 4)
      );
      if (element != null) {
        if (field.codec != null) {
          // Field-level codec present but didn't match the list type directly.
          // Fall through to the missing-codec error for the list type.
        } else {
          return ResolvedCodec(
            kind: element.kind,
            codec: element.codec,
            typeKey: directKey,
            elementTypeKey: elementKey,
            isArrayAssembly: true,
          );
        }
      } else if (field.codec == null &&
          field.kind == PropFieldKind.arrayOfNestedProps) {
        // D10/D11: List<T> where T is a nested @A2uiGenProps class -> look up T;
        // T resolves to a generated codec constant.
        return ResolvedCodec(
          kind: ResolvedCodecKind.generated,
          typeKey: directKey,
          elementTypeKey: elementKey,
          isArrayAssembly: true,
        );
      }
    }

    // Generated codec for structural enum / nested props (D11): reserve the name.
    // These kinds have no shipped leaf and no provided ref yet; they resolve to a
    // generated codec constant name.
    if (_isGeneratedCodecKind(field)) {
      // A provided codec at any level for this exact type still wins (direct
      // lookup already tried). No provided codec: resolve to generated.
      return ResolvedCodec(
        kind: ResolvedCodecKind.generated,
        typeKey: directKey,
      );
    }

    // D9: type with no codec at any level.
    final String catalogHint = catalogName == null
        ? ''
        : ' (catalog "$catalogName")';
    throw InvalidGenerationSourceError(
      'Field "${field.name}" of @A2uiGenProps class "$propsClassName"$catalogHint '
      'has type "$directKey" but no codec resolves for it. Add a codec: argument '
      'to the field (@A2uiGenProp(codec: ...)), register a codec on the props '
      'class (@A2uiGenProps(codecs: ...)) or the catalog '
      '(@A2uiGenCatalog(codecs: ...)), or use a type with a shipped codec.',
      element: element,
    );
  }

  /// Resolves [field] against one catalog context and records the resolution so
  /// a conflicting resolution in another catalog can be reported (D9).
  void checkCatalogConsistency({
    required PropFieldEntry field,
    required DartType dartType,
    required String propsClassName,
    required String catalogName,
    required Element element,
    required List<CodecRef> catalogCodecs,
    required List<CodecRef> propsCodecs,
    required Map<String, CatalogResolution> seenByTypeKey,
  }) {
    checkCatalogConsistencyByTypeKey(
      field: field,
      typeKey: nonNullableTypeKey(dartType),
      listElementTypeKey: () {
        final DartType? elementType = listElementTypeOf(dartType);
        return elementType == null ? null : nonNullableTypeKey(elementType);
      }(),
      propsClassName: propsClassName,
      catalogName: catalogName,
      element: element,
      catalogCodecs: catalogCodecs,
      propsCodecs: propsCodecs,
      seenByTypeKey: seenByTypeKey,
    );
  }

  /// String-keyed variant of [checkCatalogConsistency] (D9).
  ResolvedCodec checkCatalogConsistencyByTypeKey({
    required PropFieldEntry field,
    required String typeKey,
    String? listElementTypeKey,
    required String propsClassName,
    required String catalogName,
    required Element element,
    required List<CodecRef> catalogCodecs,
    required List<CodecRef> propsCodecs,
    required Map<String, CatalogResolution> seenByTypeKey,
  }) {
    final ResolvedCodec resolved = resolveFieldByTypeKey(
      field: field,
      typeKey: typeKey,
      listElementTypeKey: listElementTypeKey,
      propsClassName: propsClassName,
      element: element,
      catalogCodecs: catalogCodecs,
      propsCodecs: propsCodecs,
      catalogName: catalogName,
    );
    final String key = resolved.elementTypeKey ?? resolved.typeKey ?? typeKey;
    final String identity = _resolutionIdentity(resolved);
    final CatalogResolution? previous = seenByTypeKey[key];
    if (previous == null) {
      seenByTypeKey[key] = CatalogResolution(
        catalogName: catalogName,
        identity: identity,
      );
      return resolved;
    }
    if (previous.identity != identity) {
      throw InvalidGenerationSourceError(
        'The @A2uiGenProps class "$propsClassName" resolves type "$key" '
        'differently in catalog "${previous.catalogName}" (${previous.identity}) '
        'and catalog "$catalogName" ($identity). A props class registered in '
        'multiple catalogs must resolve each type to the same codec in every '
        'catalog; align the catalog codecs or the props/field codec for this type.',
        element: element,
      );
    }
    return resolved;
  }

  _LookupResult? _lookup({
    required String typeKey,
    required List<CodecRef> catalogCodecs,
    required List<CodecRef> propsCodecs,
    required CodecRef? fieldCodec,
  }) {
    // D9 level 4: field codec.
    if (fieldCodec != null && _codecMatchesType(fieldCodec, typeKey)) {
      return _LookupResult(kind: ResolvedCodecKind.provided, codec: fieldCodec);
    }
    // D9 level 3: props class codecs.
    final CodecRef? props = _findMatchingCodec(propsCodecs, typeKey);
    if (props != null) {
      return _LookupResult(kind: ResolvedCodecKind.provided, codec: props);
    }
    // D9 level 2: catalog codecs.
    final CodecRef? catalog = _findMatchingCodec(catalogCodecs, typeKey);
    if (catalog != null) {
      return _LookupResult(kind: ResolvedCodecKind.provided, codec: catalog);
    }
    // D9 level 1: shipped codecs.
    final _CodecBinding? shipped = _shipped[typeKey];
    if (shipped != null) {
      return _LookupResult(kind: ResolvedCodecKind.shippedLeaf);
    }
    return null;
  }

  static CodecRef? _findMatchingCodec(List<CodecRef> codecs, String typeKey) {
    for (final CodecRef codec in codecs) {
      if (_codecMatchesType(codec, typeKey)) return codec;
    }
    return null;
  }

  static bool _codecMatchesType(CodecRef codec, String typeKey) {
    return codec.typeArgument.replaceAll('?', '') == typeKey;
  }

  static bool isRoleCarrierKind(PropFieldKind kind) {
    return kind == PropFieldKind.action ||
        kind == PropFieldKind.child ||
        kind == PropFieldKind.childList;
  }

  static bool _isCallCarrier(PropFieldEntry field) {
    return field.calls != null || field.contract != null;
  }

  static String _roleCarrierLabel(PropFieldEntry field) {
    if (_isCallCarrier(field)) return 'call';
    return switch (field.kind) {
      PropFieldKind.action => 'action',
      PropFieldKind.child => 'child',
      PropFieldKind.childList => 'children',
      _ => field.kind.name,
    };
  }

  static bool _isGeneratedCodecKind(PropFieldEntry field) {
    if (field.kind == PropFieldKind.enumerated ||
        field.kind == PropFieldKind.nestedProps ||
        field.kind == PropFieldKind.arrayOfNestedProps) {
      return true;
    }
    // A writable structural enum is a generated codec case (D11).
    return field.kind == PropFieldKind.writable && field.enumTypeName != null;
  }

  static String _resolutionIdentity(ResolvedCodec resolved) {
    return switch (resolved.kind) {
      ResolvedCodecKind.provided =>
        'codec ${resolved.codec?.runtimeExpression ?? '<unknown>'} for ${resolved.codec?.typeArgument ?? resolved.typeKey ?? '<unknown>'}',
      ResolvedCodecKind.shippedLeaf =>
        'shipped codec for ${resolved.typeKey ?? '<unknown>'}',
      ResolvedCodecKind.roleCarrier =>
        'role carrier for ${resolved.typeKey ?? '<unknown>'}',
      ResolvedCodecKind.generated => () {
        final String typeName =
            resolved.elementTypeKey ?? resolved.typeKey ?? '<unknown>';
        return 'generated codec ${generatedCodecName(typeName)} for '
            '${resolved.typeKey ?? '<unknown>'}';
      }(),
    };
  }

  static Map<String, _CodecBinding> _shippedBindings() {
    // D11: every value kind recognized today has exactly one shipped codec
    // constant, wire shape identical to today's output.
    // Keys are non-nullable type display strings (D10).
    return <String, _CodecBinding>{
      'String': const _CodecBinding(name: 'string'),
      'bool': const _CodecBinding(name: 'boolean'),
      'int': const _CodecBinding(name: 'integer'),
      'num': const _CodecBinding(name: 'number'),
      'double': const _CodecBinding(name: 'number'),
      'List<String>': const _CodecBinding(name: 'stringList'),
      'List<num>': const _CodecBinding(name: 'numberList'),
      'List<int>': const _CodecBinding(name: 'numberList'),
      'List<double>': const _CodecBinding(name: 'numberList'),
      'List<bool>': const _CodecBinding(name: 'booleanList'),
      'Object': const _CodecBinding(name: 'dynamicValue'),
      'Object?': const _CodecBinding(name: 'any'),
      // Plain scalar carriers (A2uiGenProp.type:) map to plain shipped codecs.
      // These are not selected by Dart type lookup; they exist as shipped
      // constants for completeness.
    };
  }

  /// The shipped codec constant name for a plain scalar carrier type, or null.
  ///
  /// Plain scalar carriers are selected by `@A2uiGenProp(type:)` (the
  /// `plainType`/declared type), not by Dart type lookup.
  static String? shippedPlainCodecName(String plainType) {
    return switch (plainType) {
      'string' => 'plainString',
      'number' => 'plainNumber',
      'boolean' => 'plainBoolean',
      'integer' => 'plainNumber',
      _ => null,
    };
  }

  /// The shipped codec constant name for a Dart type key, or null.
  static String? shippedCodecNameForTypeKey(String typeKey) {
    return _shippedBindings()[typeKey]?.name;
  }

  /// Matches the D9 **provided** codecs (levels 4/3) for a field's type keys,
  /// WITHOUT the missing-codec error: returns the winning provided [CodecRef],
  /// or null when no provided codec matches. This is the lenient twin of
  /// [resolveFieldByTypeKey] for routes that accept an unmatched type opaquely
  /// (the function args route) instead of failing the build.
  ///
  /// [fieldCodec] is level 4, [propsCodecs] level 3. Shipped leaves (level 1),
  /// generated codec names (D11) and role carriers are NOT reported: the
  /// caller only needs the user-provided binding, if any.
  CodecRef? matchProvidedCodec({
    required String typeKey,
    String? listElementTypeKey,
    CodecRef? fieldCodec,
    List<CodecRef> propsCodecs = const <CodecRef>[],
  }) {
    // D9 level 4: the field's own codec, when it matches the whole property
    // type.
    if (fieldCodec != null && _codecMatchesType(fieldCodec, typeKey)) {
      return fieldCodec;
    }
    // D9 level 3: a props/function-class codec matching the whole type.
    final CodecRef? props = _findMatchingCodec(propsCodecs, typeKey);
    if (props != null) return props;
    // D10: for List<T> with no whole-list match, a level-3 codec for the
    // element type T assembles the array (the field's own codec never applies
    // to the element, mirroring [resolveFieldByTypeKey]).
    final String? elementKey =
        listElementTypeKey ?? listElementTypeKeyOf(typeKey);
    if (elementKey != null && fieldCodec == null) {
      final CodecRef? element = _findMatchingCodec(propsCodecs, elementKey);
      if (element != null) return element;
    }
    return null;
  }

  /// Validates [codecs] (a level list) for D9 duplicate-type errors.
  static void validateNoDuplicateCodecs({
    required List<CodecRef> codecs,
    required String levelName,
    required String ownerName,
    required Element element,
  }) {
    checkDuplicateCodecsInLevel(
      codecs: codecs,
      levelName: levelName,
      ownerName: ownerName,
      element: element,
    );
  }
}

class _CodecBinding {
  const _CodecBinding({required this.name});

  final String name;
}

class _LookupResult {
  const _LookupResult({required this.kind, this.codec});

  final ResolvedCodecKind kind;
  final CodecRef? codec;
}

/// Records one catalog's resolution identity for a type key (D9 cross-catalog
/// consistency check).
class CatalogResolution {
  /// Creates a resolution record.
  const CatalogResolution({required this.catalogName, required this.identity});

  /// The catalog that produced this resolution.
  final String catalogName;

  /// The resolution identity string.
  final String identity;
}
