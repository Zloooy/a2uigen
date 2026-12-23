/// Constant folding for the props pipeline: the `DartObject` → plain-Dart
/// conversions and the AST fallback folder the annotation reader uses when an
/// annotation's `computeConstantValue()` fails (the synthetic-stand-in case).
/// Pure logic: no element-model dependencies beyond `DartObject` and the AST.
library;

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/constant/value.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:collection/collection.dart';
import 'package:source_gen/source_gen.dart';

import 'package:a2ui_core/a2ui_core.dart' show AllowedCallers;
import 'package:a2uigen_annotation/annotations.dart'
    show ActionContract, CallContract, FunctionSpec, A2uiFunctionReturn;

import 'annotation_checkers.dart' show a2uiRefChecker;
import 'annotation_reader.dart' show AnnotationArgs;

/// A constant-foldable evaluation of an annotation argument expression:
/// literals, list/set/map literals (collection-if included, evaluated with
/// the surrounding constant's parameter values), and const instance
/// creations. Returns null for anything not foldable.
Object? evaluateExpression(
  Expression expression, {
  Map<String, Object?> parameters = const <String, Object?>{},
}) {
  return switch (expression) {
    // String folding covers every `StringLiteral` form (simple, adjacent,
    // interpolation) via [_stringValue]; the fold is per-argument, so a null
    // costs only its own key.
    final StringLiteral literal => _stringValue(literal),
    final DoubleLiteral literal => literal.value,
    final IntegerLiteral literal => literal.value,
    final BooleanLiteral literal => literal.value,
    final NullLiteral _ => null,
    final Identifier identifier => parameters[identifier.name],
    final ListLiteral literal => _evaluateListLiteral(
      literal,
      parameters: parameters,
    ),
    // A `{...}` literal: a map folds to `Map<String, Object?>`, a set to
    // `Set<Object?>`. An empty `{}` with no set context is a map, as in Dart.
    final SetOrMapLiteral literal =>
      literal.isMap
          ? _evaluateMapLiteral(literal, parameters: parameters)
          : literal.isSet
          ? _evaluateSetLiteral(literal, parameters: parameters)
          : literal.elements.isEmpty ||
                literal.elements.first is MapLiteralEntry
          ? _evaluateMapLiteral(literal, parameters: parameters)
          : _evaluateSetLiteral(literal, parameters: parameters),
    final InstanceCreationExpression creation => _evaluateCreation(
      creation.argumentList,
      parameters: parameters,
    ),
    // In parsed/unresolved AST, const constructor invocations (e.g.
    // `A2uiAction(...)`) may appear as MethodInvocation rather than
    // InstanceCreationExpression. Fold them as creations when the callee looks
    // like a constructor (uppercase name).
    final MethodInvocation invocation => _evaluateMethodInvocation(
      invocation,
      parameters: parameters,
    ),
    _ => null,
  };
}

Object? _evaluateMethodInvocation(
  MethodInvocation invocation, {
  required Map<String, Object?> parameters,
}) {
  final String name = invocation.methodName.name;
  if (name.isEmpty) return null;
  final String first = name[0];
  final bool looksLikeConstructor =
      first.toUpperCase() == first && first.toLowerCase() != first;
  if (!looksLikeConstructor) return null;
  return _evaluateCreation(invocation.argumentList, parameters: parameters);
}

/// The value of the string literal [literal], or null when it is not a
/// constant string without interpolation.
///
/// Adds one repair the analyzer's V1 view cannot do: a V1 `StringInterpolation`
/// whose source is actually interpolation-free (every `$` escaped) folds to null
/// through `stringValue`, so such a literal is re-read from its source and
/// folded through the lexer's unescaper. A genuinely interpolated literal still
/// folds to null.
String? _stringValue(StringLiteral literal) {
  final String? direct = literal.stringValue;
  if (direct != null) return direct;
  if (literal is! StringInterpolation) return null;
  // An `InterpolationExpression` whose source is an *escaped* dollar still
  // folds; a real interpolation (`${expr}`, or unescaped `$name`) folds to null.
  final String source = literal.toSource();
  for (final InterpolationElement element in literal.elements) {
    if (element case final InterpolationString _) {
      continue;
    } else if (element case final InterpolationExpression expression) {
      // Locate the `$` the lexer read and check it is backslash-escaped.
      final int start = element.offset - literal.offset;
      final int at = source.indexOf(r'$', start);
      final bool escaped =
          at > 0 &&
          source[at - 1] == r'\' &&
          expression.expression is Identifier;
      if (!escaped) return null;
    } else {
      return null;
    }
  }
  // Re-fold the source through the lexer's unescaper.
  try {
    return _unescapeStringSource(source);
  } on Object {
    // A source the unescaper rejects (an invalid escape) is not a constant
    // string. Fold to null.
    return null;
  }
}

/// The unescaped value of a single interpolation-free quoted Dart string
/// [source] (mirrors `_fe_analyzer_shared`'s `unescapeString`). Throws when the
/// source is not a quoted literal.
String _unescapeStringSource(String source) {
  int start = 0;
  bool raw = false;
  if (source.startsWith('r') && source.length > 2) {
    raw = true;
    start = 1;
  }
  String quote;
  if (source.startsWith("'''", start)) {
    quote = "'''";
  } else if (source.startsWith('"""', start)) {
    quote = '"""';
  } else if (source.startsWith("'", start)) {
    quote = "'";
  } else if (source.startsWith('"', start)) {
    quote = '"';
  } else {
    throw const FormatException('not a quoted string');
  }
  if (!source.endsWith(quote) || source.length < start + 2 * quote.length) {
    throw const FormatException('unterminated string');
  }
  final String contents = source.substring(
    start + quote.length,
    source.length - quote.length,
  );
  if (raw) return contents;
  final StringBuffer value = StringBuffer();
  for (int i = 0; i < contents.length; i++) {
    final String ch = contents[i];
    if (ch != r'\') {
      value.write(ch);
      continue;
    }
    if (i + 1 >= contents.length) throw const FormatException('trailing \\');
    final String esc = contents[++i];
    switch (esc) {
      case r'\':
        value.write(r'\');
      case "'":
        value.write("'");
      case '"':
        value.write('"');
      case r'$':
        value.write(r'$');
      case 'n':
        value.write('\n');
      case 'r':
        value.write('\r');
      case 't':
        value.write('\t');
      case 'b':
        value.write('\b');
      case 'f':
        value.write('\f');
      case 'v':
        value.write('\v');
      case 'a':
        value.write('\x07');
      case '0':
        value.write('\x00');
      case 'u':
      case 'x':
        // \xXX, \uXXXX, and \u{...}: parse the hex run the Dart lexer
        // would accept.
        if (esc == 'u' && i + 1 < contents.length && contents[i + 1] == '{') {
          final int close = contents.indexOf('}', i + 2);
          if (close < 0) throw const FormatException('bad \\u{}');
          final String hex = contents.substring(i + 2, close);
          final int? code = int.tryParse(hex, radix: 16);
          if (code == null) throw const FormatException('bad \\u{} hex');
          value.writeCharCode(code);
          i = close;
        } else {
          final int digits = esc == 'x' ? 2 : 4;
          if (i + digits >= contents.length) {
            throw const FormatException('truncated hex escape');
          }
          final String hex = contents.substring(i + 1, i + 1 + digits);
          final int? code = int.tryParse(hex, radix: 16);
          if (code == null) throw const FormatException('bad hex escape');
          value.writeCharCode(code);
          i += digits;
        }
      default:
        throw FormatException('invalid escape \\$esc');
    }
  }
  return value.toString();
}

Map<String, Object?> _evaluateMapLiteral(
  SetOrMapLiteral literal, {
  required Map<String, Object?> parameters,
}) {
  final Map<String, Object?> entries = <String, Object?>{};
  for (final CollectionElement element in literal.elements) {
    if (element case final MapLiteralEntry entry) {
      final Object? key = evaluateExpression(entry.key, parameters: parameters);
      entries['$key'] = evaluateExpression(entry.value, parameters: parameters);
    }
  }
  return entries;
}

Set<Object?> _evaluateSetLiteral(
  SetOrMapLiteral literal, {
  required Map<String, Object?> parameters,
}) {
  final Set<Object?> items = <Object?>{};
  for (final CollectionElement element in literal.elements) {
    if (element case final Expression expression) {
      items.add(evaluateExpression(expression, parameters: parameters));
    }
  }
  return items;
}

List<Object?> _evaluateListLiteral(
  ListLiteral literal, {
  required Map<String, Object?> parameters,
}) {
  final List<Object?> items = <Object?>[];
  for (final CollectionElement element in literal.elements) {
    switch (element) {
      case final IfElement ifElement:
        final Object? condition = evaluateExpression(
          ifElement.expression,
          parameters: parameters,
        );
        final bool truthy =
            condition == true || (condition != null && condition is! bool);
        if (truthy) {
          items.addAll(
            _evaluateCollectionElements(
              ifElement.thenElement,
              parameters: parameters,
            ),
          );
        } else if (ifElement.elseElement case final CollectionElement e) {
          items.addAll(_evaluateCollectionElements(e, parameters: parameters));
        }
      case final Expression expression:
        items.add(evaluateExpression(expression, parameters: parameters));
      default:
        break;
    }
  }
  return items;
}

List<Object?> _evaluateCollectionElements(
  CollectionElement element, {
  required Map<String, Object?> parameters,
}) {
  if (element is Expression) {
    return <Object?>[evaluateExpression(element, parameters: parameters)];
  }
  return const <Object?>[];
}

AnnotationArgs _evaluateCreation(
  ArgumentList argumentList, {
  required Map<String, Object?> parameters,
}) {
  final Map<String, Object?> fields = <String, Object?>{};
  final List<Object?> positional = <Object?>[];
  final Map<String, Expression> expressions = <String, Expression>{};
  for (final Argument argument in argumentList.arguments) {
    if (argument case final NamedArgument named) {
      fields[named.name.lexeme] = evaluateExpression(
        named.argumentExpression,
        parameters: parameters,
      );
      expressions[named.name.lexeme] = named.argumentExpression;
    } else {
      positional.add(
        evaluateExpression(argument.argumentExpression, parameters: parameters),
      );
    }
  }
  return AnnotationArgs(fields, positional, expressions: expressions);
}

/// The `validate` tri-state folded off an annotation — the
/// `A2uiGenComponent.validate` / `A2uiGenProp.validate` keys.
///
/// [constant] is the constant route's BoolState and [ast] the declaration-AST
/// fold (the same two-route pattern `requiresUserActivation` is read with). A
/// null from both is the *absent* flag, so a non-constant expression must not
/// read as absent: when [declares] reports the argument is spelled but neither
/// route folds it, the build fails naming [description] and [key].
bool? validateFlag({
  required bool? constant,
  required bool? Function() ast,
  required bool Function() declares,
  required String description,
  required String key,
}) {
  if (constant != null) return constant;
  final bool? folded = ast();
  if (folded != null) return folded;
  if (declares()) {
    throw InvalidGenerationSourceError(
      '$description $key: it must be a `const` bool literal — a variable, '
      'a getter, or any other non-constant expression cannot be folded at '
      'build time.',
    );
  }
  return null;
}

num? numberValue(DartObject? object) {
  if (object == null || object.isNull) return null;
  if (object.toIntValue() case final int i) return i;
  if (object.toDoubleValue() case final double d) return d;
  return null;
}

/// A constant [DartObject] list as a plain Dart `List<Object?>` (the
/// `@A2uiGenProp(oneOf:)` / class-level `@A2uiGenProp(anyOf:)` passthroughs), or
/// null when the object is not a list.
List<Object?>? plainList(DartObject? object) {
  final List<Object?>? list = object
      ?.toListValue()
      ?.map(dartObjectToPlain)
      .toList();
  if (list == null) return null;
  return <Object?>[...list];
}

/// A constant [DartObject] as a plain Dart value (`String`/`num`/`bool`/
/// `List`/`Map`), for `@A2uiGenProp(defaultValue:)`.
Object? dartObjectToPlain(DartObject? object) {
  if (object == null) return null;
  if (object.isNull) return null;
  if (object.toBoolValue() case final bool b) return b;
  if (object.toIntValue() case final int i) return i;
  if (object.toDoubleValue() case final double d) return d;
  if (object.toStringValue() case final String s) return s;
  // NOTE: avoid pattern-matching with reified generic type args here
  // (`List<DartObject>`, `Map<DartObject, DartObject>`, etc.). analyzer's
  // `toMapValue()` is typed as `Map<DartObject?, DartObject?>?` and in some
  // build contexts the runtime reified type does not match a non-nullable
  // pattern, causing the match to fail and the whole value to be treated as
  // un-foldable (silently returning null). That drops @call whitelists.
  final List<DartObject>? listValue = object.toListValue();
  if (listValue != null) {
    return <Object?>[
      for (final DartObject? e in listValue) dartObjectToPlain(e),
    ];
  }
  final Set<DartObject>? setValue = object.toSetValue();
  if (setValue != null) {
    // JSON has no set type; preserve insertion order as a list so callers like
    // code_emitter._dartLiteral can render the value.
    return <Object?>[
      for (final DartObject? e in setValue) dartObjectToPlain(e),
    ];
  }
  final Map<DartObject?, DartObject?>? mapValue = object.toMapValue();
  if (mapValue != null) {
    return <Object?, Object?>{
      for (final MapEntry<DartObject?, DartObject?> entry in mapValue.entries)
        dartObjectToPlain(entry.key): dartObjectToPlain(entry.value),
    };
  }
  return null;
}

/// The name of the enum constant [object] represents: the name of the
/// constant variable it folds to, or the property name of a `Foo.bar`
/// expression on the AST fallback route.
String? enumMemberName(DartObject object) {
  if (object.variable case final VariableElement variable) {
    return variable.name;
  }
  return null;
}

/// The name of the enum constant [expression] names — the `bar` of
/// `Foo.bar` on the AST fallback route. The receiver must be the enum class
/// [enumName] (matched by declared name, structural), and the member must
/// resolve to a constant of that enum.
String? enumMemberFromExpression(Expression? expression, String enumName) {
  final Element? element = switch (expression) {
    final PrefixedIdentifier id => id.identifier.element,
    final PropertyAccess access => access.propertyName.element,
    _ => null,
  };
  if (element case final FieldElement constant) {
    if (constant.isEnumConstant && constant.enclosingElement.name == enumName) {
      return constant.name;
    }
  }
  return null;
}

/// The JSON scalar vocabulary `@A2uiGenProp(type:)` carries — the
/// generator-package spelling of the annotation's `RemovedScalar`. The reader
/// folds the annotation value into this enum's [wire] spellings; the model
/// and the emitters keep plain Strings (only the annotation values are typed).
enum ScalarCarrier {
  string('string'),
  number('number'),
  integer('integer'),
  boolean('boolean');

  const ScalarCarrier(this.wire);

  /// The JSON `type` string this member emits.
  final String wire;
}

/// The `RemovedScalar` member name [expression] names on the AST fallback route
/// (the `bar` of `RemovedScalar.bar`), recognized structurally by declared class
/// name the way [enumMemberFromExpression] recognizes `A2uiReturnType.bar`.
String? scalarMemberFromExpression(Expression? expression) =>
    enumMemberFromExpression(expression, 'RemovedScalar');

/// The constant `RemovedScalar` value [object] folds to — the plain JSON type
/// string its member spells ([ScalarCarrier.wire]) — or null when the object is
/// absent, null, spelled for a foreign class, or names a member outside the
/// four scalars.
String? scalarFromObject(DartObject? object) {
  if (object == null || object.isNull) return null;
  if (object.type case final InterfaceType interface) {
    if (interface.element.name != 'RemovedScalar') return null;
  } else {
    return null;
  }
  final String? member = enumMemberName(object);
  return ScalarCarrier.values
      .where((ScalarCarrier value) => value.name == member)
      .map((ScalarCarrier value) => value.wire)
      .firstOrNull;
}

/// The `RemovedFormat` member name [expression] names on the AST fallback route
/// (the `bar` of `RemovedFormat.bar`), recognized structurally by declared class
/// name. See [formatWire] for the member-name-to-wire mapping.
String? formatMemberFromExpression(Expression? expression) =>
    enumMemberFromExpression(expression, 'RemovedFormat');

/// The constant `RemovedFormat` value [object] folds to — the JSON Schema
/// spelling of its member ([formatWire]) — or null when the object is absent,
/// null, spelled for a foreign class, or names an unknown member.
String? formatFromObject(DartObject? object) {
  if (object == null || object.isNull) return null;
  if (object.type case final InterfaceType interface) {
    if (interface.element.name != 'RemovedFormat') return null;
  } else {
    return null;
  }
  return formatWire(enumMemberName(object));
}

/// The wire spelling of an `RemovedFormat` member name: the member name IS the
/// emitted `format` string (`dateTime`, not `date-time`). An unknown member
/// name folds to null.
String? formatWire(String? member) => switch (member) {
  'dateTime' || 'email' || 'uri' => member,
  _ => null,
};

/// The `'$ref'` key of the wire-form map an [A2uiGenRef] folds to.
const String kRefKey = r'$ref';

/// Resolves the `A2uiGenRef` class beside the library currently being read, set
/// by `annotation_reader.dart` before a fold consults the AST route. The parsed
/// declaration AST carries no resolved elements, so the `A2uiGenRef.<member>`
/// named-constant spelling is matched structurally against the class this
/// resolver reports.
typedef RefClassResolver = InterfaceElement? Function();

/// The active [RefClassResolver], or null (the named-constant spelling then
/// folds through resolved elements only).
RefClassResolver? refClassResolver;

/// Whether [element] is the `A2uiGenRef` class — recognized by the canonical-URI
/// checker ([a2uiRefChecker]), never by declared name, so a host-declared
/// `class A2uiGenRef` is not a ref.
bool _isCanonicalRefClass(InterfaceElement element) =>
    a2uiRefChecker.isExactly(element);

/// The `A2uiGenRef` class [resolverResult] reports when the checker accepts its
/// declaring URI, or null. The lexeme stays the structural spelling discriminator
/// the parsed tree forces; the class identity is decided here, so a
/// host-declared `class A2uiGenRef` never folds as a ref.
InterfaceElement? _canonicalRefClass(InterfaceElement? resolverResult) =>
    resolverResult != null && _isCanonicalRefClass(resolverResult)
    ? resolverResult
    : null;

/// The canonical `A2uiGenRef` class [expression]'s receiver resolves to, or null
/// when the receiver resolves nowhere or to a class the checker rejects. Covers
/// the `PrefixedIdentifier` spelling (`A2uiGenRef.dataBinding`).
InterfaceElement? _resolvedCanonicalRefClass(PrefixedIdentifier id) {
  if (id.prefix.element case final InterfaceElement receiver) {
    return _canonicalRefClass(receiver);
  }
  return _canonicalRefClass(refClassResolver?.call());
}

/// The canonical `A2uiGenRef` class the zero-argument `A2uiGenRef.<member>`
/// `MethodInvocation` spelling names, or null when the receiver lexeme is not
/// `A2uiGenRef` or the class the [refClassResolver] reports is not the canonical
/// one.
InterfaceElement? _refClassForInvocation(MethodInvocation invocation) {
  final String? receiver = switch (invocation.target) {
    final PrefixedIdentifier id => id.identifier.name,
    final SimpleIdentifier id => id.name,
    _ => null,
  };
  if (receiver != 'A2uiGenRef') return null;
  return _canonicalRefClass(refClassResolver?.call());
}

/// The constant `A2uiGenRef` value [object] folds to — the wire-form
/// `{'$ref': target}` map — or null when the object is absent, null, or not an
/// `A2uiGenRef` (recognized by the canonical-URI checker). An `A2uiGenRef` whose
/// `_ref` field is known-empty is malformed and fails the build naming
/// [fieldName].
Map<String, Object?>? refFromObject(DartObject? object, String fieldName) {
  if (object == null || object.isNull) return null;
  if (object.type case final InterfaceType interface) {
    if (!_isCanonicalRefClass(interface.element)) return null;
  } else {
    return null;
  }
  final DartObject? refField = object.getField('_ref');
  if (refField == null) {
    // Fields cannot be read at all (a synthetic stand-in): not foldable on
    // this route — contribute nothing.
    return null;
  }
  final String? target = refField.toStringValue();
  if (target != null) {
    if (target.isEmpty) {
      // A *known-empty* `'$ref'` is malformed and fails the build.
      throw InvalidGenerationSourceError(
        '@A2uiGenProp on field "$fieldName" declares an A2uiGenRef with an empty '
        r"'$ref': A2uiGenRef.def('') is never a valid target — pass the "
        r"'$ref' string (a published common_types.json#/\$defs/... target or "
        r'a catalog-local #/$defs/... name).',
        element: object.variable,
      );
    }
    return <String, Object?>{kRefKey: target};
  }
  // `toStringValue()` null: the `_ref` state is not one the evaluator can
  // represent. Not foldable on this route; the caller's AST route folds it.
  return null;
}

/// The constant `List<A2uiGenRef>` [object] folded to the plain wire-form
/// member list (the `@A2uiGenProp(oneOf:)` / class-level `@A2uiGenProp(anyOf:)`
/// passthroughs), or null when the object is not a list. Every member must
/// fold to an `A2uiGenRef`; a member that is not one fails the build naming
/// [fieldName].
///
/// A list whose members are all *named constants* (`A2uiGenRef.dataBinding`)
/// yields null: the analyzer does not expose such a `List<A2uiGenRef>` constant
/// as a list value. The caller's AST route folds that spelling instead.
List<Object?>? refListFromObject(DartObject? object, String fieldName) {
  final List<DartObject>? list = object?.toListValue();
  if (list == null) return null;
  final List<Object?> members = <Object?>[];
  for (final DartObject element in list) {
    final Map<String, Object?>? member = refFromObject(element, fieldName);
    if (member != null) {
      members.add(member);
      continue;
    }
    // Malformed empty def already threw in refFromObject.
    final bool isRefType =
        element.type is InterfaceType &&
        _isCanonicalRefClass((element.type as InterfaceType).element);
    if (isRefType) {
      // Un-foldable named-constant ref: decline so AST route can fold it.
      return null;
    }
    // Raw schema literal (map/list/scalar) — pass through as plain JSON-like.
    final Object? plain = dartObjectToPlain(element);
    if (plain is Map ||
        plain is List ||
        plain is String ||
        plain is num ||
        plain is bool) {
      members.add(plain);
      continue;
    }
    throw InvalidGenerationSourceError(
      '@A2uiGenProp on field "$fieldName" declares an A2uiGenRef the reader '
      'cannot fold: every oneOf/anyOf member must be an A2uiGenRef '
      '(A2uiGenRef.dataBinding, A2uiGenRef.functionCall, or A2uiGenRef.def(...)) '
      'or a raw schema map/list literal.',
    );
  }
  return members;
}

/// Whether the `@A2uiGenProp` [annotation] constant carries a **typed**
/// `oneOf`/`anyOf` (its field's element type is the recognized `A2uiGenRef` class)
/// rather than the legacy `List<Object?>` map-literal spelling. The hard switch
/// keys on the *declared field type*.
bool isTypedRefListField(DartObject? annotation, String fieldName) {
  final DartObject? field = annotation?.getField(fieldName);
  if (field == null || field.isNull) return false;
  if (field.type case final InterfaceType interface) {
    for (final DartType argument in interface.typeArguments) {
      if (argument case final InterfaceType element) {
        if (_isCanonicalRefClass(element.element)) return true;
      }
    }
  }
  return false;
}

/// Whether the `@A2uiGenProp` [annotation] constant carries a **typed**
/// `format`/`type` (its field's type is the recognized `RemovedFormat`/`RemovedScalar`
/// enum) rather than the legacy plain-`String` spelling. Same discriminator as
/// [isTypedRefListField].
bool isTypedEnumField(DartObject? annotation, String fieldName) {
  final DartObject? field = annotation?.getField(fieldName);
  if (field == null || field.isNull) return false;
  if (field.type case final InterfaceType interface) {
    final String? name = interface.element.name;
    return name == 'RemovedFormat' || name == 'RemovedScalar';
  }
  return false;
}

/// The static field [name] declared on [klass] (or inherited through its
/// supertypes), or null. Used by [refFromExpression] when the parsed
/// declaration AST's identifiers carry no resolved elements.
FieldElement? staticFieldNamed(InterfaceElement klass, String name) {
  for (final InterfaceType type in klass.allSupertypes) {
    final FieldElement? field = type.element.getField(name);
    if (field != null && field.isStatic) return field;
  }
  return klass.getField(name);
}

/// The `A2uiGenRef.def('...')` creation [expression] folds to on the AST fallback
/// route — the positional `'$ref'` string through [evaluateExpression] —
/// producing the wire-form `{'$ref': target}` map, or null when the expression
/// is not an `A2uiGenRef.def` creation. An empty target fails the build naming
/// [fieldName], mirroring [refFromObject] on the constant route.
///
/// The parsed (unresolved) AST represents `A2uiGenRef.def('...')` as a
/// `MethodInvocation` (the V1 `InstanceCreationExpression` node exists only in a
/// resolved tree), so both node shapes fold the same way.
Map<String, Object?>? refFromExpression(
  Expression? expression,
  String fieldName,
) {
  // The creation spellings: `A2uiGenRef.def('...')` as a resolved
  // `InstanceCreationExpression` or a parsed `MethodInvocation`. A zero-argument
  // invocation on `A2uiGenRef` whose member names a declared static field is
  // matched as the named constant below instead.
  ArgumentList? arguments;
  String? className;
  String? constructorName;
  if (expression case final InstanceCreationExpression creation) {
    // The resolved creation's class decides when the tree carries one: a
    // same-named creation the host declares folds as nothing.
    final Element? creationClass = creation.constructorName.type.element;
    final InterfaceElement? resolved = creationClass is InterfaceElement
        ? _canonicalRefClass(creationClass)
        : null;
    if (creationClass != null && resolved == null) {
      return null;
    }
    arguments = creation.argumentList;
    className = creation.constructorName.type.name.lexeme;
    constructorName = creation.constructorName.name?.name;
  } else if (expression case final MethodInvocation invocation) {
    final InterfaceElement? klass = _refClassForInvocation(invocation);
    final bool namedConstant =
        klass != null &&
        invocation.argumentList.arguments.isEmpty &&
        staticFieldNamed(klass, invocation.methodName.name) != null;
    if (!namedConstant) {
      final String? receiver = switch (invocation.target) {
        final PrefixedIdentifier id => id.identifier.name,
        final SimpleIdentifier id => id.name,
        _ => null,
      };
      arguments = invocation.argumentList;
      className = receiver;
      constructorName = invocation.methodName.name;
    }
  }
  if (arguments != null) {
    if (className != 'A2uiGenRef' || constructorName != 'def') return null;
    if (arguments.arguments.length != 1 ||
        arguments.arguments.single is NamedArgument) {
      throw InvalidGenerationSourceError(
        '@A2uiGenProp on field "$fieldName" declares an A2uiGenRef creation the '
        'reader cannot fold: the only constructor is A2uiGenRef.def with one '
        r"positional '$ref' string.",
      );
    }
    final Object? target = _foldRefTarget(
      arguments.arguments.single.argumentExpression,
    );
    if (target is! String) {
      // The positional argument is not a constant String expression: this
      // route cannot fold the creation — contribute nothing (per-argument
      // tolerance; [refFromObject] reports malformed refs).
      return null;
    }
    if (target.isEmpty) {
      throw InvalidGenerationSourceError(
        '@A2uiGenProp on field "$fieldName" declares an A2uiGenRef with an empty '
        r"'$ref': A2uiGenRef.def('') is never a valid target — pass the "
        r"'$ref' string (a published common_types.json#/\$defs/... target or "
        r'a catalog-local #/$defs/... name).',
      );
    }
    return <String, Object?>{kRefKey: target};
  }

  // The named-constant spelling (`A2uiGenRef.dataBinding`): the parsed AST's
  // identifiers carry no resolved elements, so a `PrefixedIdentifier` is matched
  // structurally (`<ClassName>.<member>`) and the field resolved through the
  // element model by name, as `scalarMemberFromExpression` matches the enum
  // spellings. A `MethodInvocation` reaching here (arguments null) is the same
  // spelling a parsed tree hands back as a zero-argument static-getter call.
  FieldElement? constant;
  if (expression case final PrefixedIdentifier id) {
    final InterfaceElement? klass = _resolvedCanonicalRefClass(id);
    if (klass != null) {
      constant = staticFieldNamed(klass, id.identifier.name);
    }
  } else if (expression case final PropertyAccess access) {
    final Element? element = access.propertyName.element;
    if (element case final FieldElement field) {
      if (element.enclosingElement case final InterfaceElement enclosing) {
        if (_isCanonicalRefClass(enclosing)) constant = field;
      }
    }
  } else if (expression case final MethodInvocation invocation) {
    final InterfaceElement? klass = _refClassForInvocation(invocation);
    if (klass != null) {
      constant = staticFieldNamed(klass, invocation.methodName.name);
    }
  }
  if (constant == null) return null;
  // The named constant's *initializer* AST first: `A2uiGenRef.dataBinding =
  // A2uiGenRef.def('...')` is itself a foldable creation. A concatenated
  // initializer is not a constant expression the AST folder can represent, so
  // the DartObject route below folds the computed value instead. A constant
  // neither route can fold contributes nothing (per-argument tolerance).
  final Expression? initializer = constant.constantInitializer;
  if (initializer != null) {
    final Map<String, Object?>? folded = refFromExpression(
      initializer,
      fieldName,
    );
    if (folded != null) return folded;
  }
  final DartObject? constantValue = constant.computeConstantValue();
  if (constantValue != null) {
    final DartObject? refField = constantValue.getField('_ref');
    final String? target = refField?.toStringValue();
    if (target != null) {
      if (target.isEmpty) {
        // A *known-empty* `'$ref'` is malformed and fails the build —
        // the constant route is authoritative for it.
        throw InvalidGenerationSourceError(
          '@A2uiGenProp on field "$fieldName" declares an A2uiGenRef with an empty '
          r"'$ref': A2uiGenRef.def('') is never a valid target — pass the "
          r"'$ref' string (a published common_types.json#/\$defs/... target "
          r'or a catalog-local #/$defs/... name).',
          element: constantValue.variable,
        );
      }
      return <String, Object?>{kRefKey: target};
    }
    // The `_ref` state the evaluator cannot represent (a concatenated
    // constant): the value is not authoritative here, and the initializer AST
    // route above already declined it.
  }
  return null;
}

/// The value of the `A2uiGenRef.def(...)` positional `'$ref'` argument [arg] on
/// the AST route, or null when the folder cannot represent it.
///
/// Beyond [evaluateExpression]'s literal fold, this covers the *identifier*
/// spelling of an interpolation the fixture rides: a `$name` interpolation whose
/// `name` does not resolve is literal text (the lexer read a `$` the source
/// never interpolated), so the whole literal re-folds through the lexer's
/// unescaper. A resolvable interpolation is a genuine non-constant string and
/// folds to null.
String? _foldRefTarget(Expression arg) {
  final Object? direct = evaluateExpression(arg);
  if (direct is String) return direct;
  if (arg case final AdjacentStrings adjacent) {
    final StringBuffer value = StringBuffer();
    for (final StringLiteral part in adjacent.strings) {
      final String? folded = _foldRefTarget(part);
      if (folded == null) return null;
      value.write(folded);
    }
    return value.toString();
  }
  if (arg is! StringInterpolation) return null;
  for (final InterpolationElement element in arg.elements) {
    if (element case final InterpolationExpression expression) {
      // Only the `$name` spelling (no braces) whose identifier resolves to
      // nothing is literal text; anything else is a real interpolation.
      if (expression.rightBracket != null) return null;
      if (expression.expression case final Identifier identifier) {
        if (identifier.element != null) return null;
      } else {
        return null;
      }
    } else if (element is! InterpolationString) {
      return null;
    }
  }
  try {
    return _unescapeStringSource(arg.toSource());
  } on Object {
    return null;
  }
}

/// Whether [item] is one of the two `A2uiGenRef` spellings the typed route accepts,
/// matched structurally (the parsed tree carries no resolved elements): an
/// `A2uiGenRef.def(...)` creation, or an `A2uiGenRef.<member>` named constant.
bool _isRefSpelling(Expression item) {
  if (item case final InstanceCreationExpression creation) {
    // The resolved creation's constructor class decides when the tree carries
    // one; the lexeme only pins the `def` member.
    final Element? creationClass = creation.constructorName.type.element;
    final InterfaceElement? klass = creationClass is InterfaceElement
        ? _canonicalRefClass(creationClass)
        : null;
    if (klass != null) {
      return creation.constructorName.name?.name == 'def';
    }
    return creation.constructorName.type.name.lexeme == 'A2uiGenRef' &&
        creation.constructorName.name?.name == 'def';
  }
  if (item case final PrefixedIdentifier id) {
    return _resolvedCanonicalRefClass(id) != null;
  }
  if (item case final MethodInvocation invocation) {
    final InterfaceElement? klass = _refClassForInvocation(invocation);
    if (klass == null) return false;
    if (invocation.argumentList.arguments.isEmpty) {
      // The named-constant spelling: the member must be a declared static
      // field of the class.
      return staticFieldNamed(klass, invocation.methodName.name) != null;
    }
    // The creation spelling: `A2uiGenRef.def(...)`.
    return invocation.methodName.name == 'def';
  }
  return false;
}

/// A `List<A2uiGenRef|Object?>` literal [expression] folded to a plain member
/// list on the AST fallback route. Members that are A2uiGenRef spellings are
/// folded to wire-form `{'$ref': ...}` maps; raw schema literals (maps/lists/
/// scalars) are passed through as plain JSON-like values. Returns null when the
/// expression is not a list literal or a member cannot be folded. Malformed refs
/// (e.g. empty `A2uiGenRef.def('')`) throw.
List<Object?>? refListFromExpression(Expression? expression, String fieldName) {
  if (expression is! ListLiteral) return null;
  final List<Object?> members = <Object?>[];
  for (final CollectionElement element in expression.elements) {
    if (element is! Expression) return null;
    final Expression item = element;
    if (_isRefSpelling(item)) {
      final Map<String, Object?>? member = refFromExpression(item, fieldName);
      if (member == null) {
        // A named A2uiGenRef constant the route cannot represent folds to
        // nothing; preserve existing behavior by skipping.
        if (item case final PrefixedIdentifier id) {
          if (_resolvedCanonicalRefClass(id) != null) {
            continue;
          }
        }
        if (item case final PropertyAccess access) {
          final Element? el = access.propertyName.element;
          if (el is FieldElement &&
              el.enclosingElement is InterfaceElement &&
              _isCanonicalRefClass(el.enclosingElement as InterfaceElement)) {
            continue;
          }
        }
        if (item is MethodInvocation) {
          final InterfaceElement? klass = _refClassForInvocation(item);
          if (klass != null && item.argumentList.arguments.isEmpty) {
            continue;
          }
        }
        throw InvalidGenerationSourceError(
          '@A2uiGenProp on field "$fieldName" declares a oneOf/anyOf member the '
          'reader cannot fold: every member must be an A2uiGenRef '
          '(A2uiGenRef.dataBinding, A2uiGenRef.functionCall, or A2uiGenRef.def(...)) '
          'or a raw schema literal.',
        );
      }
      members.add(member);
      continue;
    }
    // Raw schema literal.
    final Object? plain = evaluateExpression(item);
    if (plain is Map ||
        plain is List ||
        plain is String ||
        plain is num ||
        plain is bool) {
      members.add(plain);
      continue;
    }
    // Not foldable on this route.
    return null;
  }
  return members;
}

/// The constant [AllowedCallers] value folded from [object], or null when
/// [object] is absent/null or not a recognized `AllowedCallers` enum constant.
AllowedCallers? allowedCallersFromObject(DartObject? object) {
  if (object == null || object.isNull) return null;
  if (object.type case final InterfaceType interface) {
    if (interface.element.name != 'AllowedCallers') return null;
  } else {
    return null;
  }
  final String? member = enumMemberName(object);
  return AllowedCallers.values
      .where((AllowedCallers value) => value.name == member)
      .firstOrNull;
}

/// A constant [FunctionSpec] value folded from [object], or null when [object]
/// is absent/null.
///
/// Throws [InvalidGenerationSourceError] when [object] is present but cannot be
/// folded into a valid [FunctionSpec] — a declared @call whitelist must never
/// silently degrade to "no calls".
FunctionSpec? functionSpecFromObject(DartObject? object, {String? fieldName}) {
  if (object == null || object.isNull) return null;
  final String? name = object.getField('name')?.toStringValue();
  final DartObject? schemaField = object.getField('argumentSchemaMap');
  final Object? schemaPlain = dartObjectToPlain(schemaField);
  if (name == null || schemaPlain is! Map) {
    final String where = fieldName == null ? '' : ' on field "$fieldName"';
    throw InvalidGenerationSourceError(
      '@A2uiGenProp$where declares a FunctionSpec in calls: that the reader '
      'cannot fold: expected a const FunctionSpec with a String `name` and a '
      'const-map `argumentSchemaMap` (JSON-plain values only). '
      'Got name=${name == null ? '<unreadable>' : '"$name"'}, '
      'argumentSchemaMap=${schemaPlain == null ? '<unreadable>' : schemaPlain.runtimeType}.',
    );
  }
  final Map<String, Object?> argumentSchemaMap = <String, Object?>{
    for (final MapEntry<Object?, Object?> entry in schemaPlain.entries)
      '${entry.key}': entry.value,
  };
  final AllowedCallers? allowedCallers = allowedCallersFromObject(
    object.getField('allowedCallers'),
  );
  final A2uiFunctionReturn? returnType = _functionReturnFromObject(
    object.getField('returnType'),
  );
  final String? description = object.getField('description')?.toStringValue();
  final bool? requiresUserActivation = object
      .getField('requiresUserActivation')
      ?.toBoolValue();
  return FunctionSpec(
    name,
    argumentSchemaMap,
    returnType: returnType,
    description: description,
    allowedCallers: allowedCallers,
    requiresUserActivation: requiresUserActivation,
  );
}

A2uiFunctionReturn? _functionReturnFromObject(DartObject? object) {
  if (object == null || object.isNull) return null;
  final DartType? type = object.type;
  final String? typeName = type is InterfaceType ? type.element.name : null;
  return switch (typeName) {
    'A2uiStringReturn' => const A2uiFunctionReturn.string(),
    'A2uiNumberReturn' => const A2uiFunctionReturn.number(),
    'A2uiBooleanReturn' => const A2uiFunctionReturn.boolean(),
    'A2uiArrayReturn' => const A2uiFunctionReturn.array(),
    'A2uiAnyReturn' => const A2uiFunctionReturn.any(),
    'A2uiVoidReturn' => const A2uiFunctionReturn.void_(),
    'A2uiValidationResultReturn' => const A2uiFunctionReturn.validationResult(),
    'A2uiObjectReturn' => const A2uiFunctionReturn.object(),
    _ => null,
  };
}

/// A constant `List<FunctionSpec>` folded to a plain Dart list, or null when
/// [object] is absent/null (the annotation did not declare `calls:`).
///
/// Throws [InvalidGenerationSourceError] when [object] is present but any
/// element cannot be folded — a declared @call whitelist must never silently
/// degrade to "no calls".
List<FunctionSpec>? functionSpecListFromObject(
  DartObject? object, {
  String? fieldName,
}) {
  if (object == null || object.isNull) return null;
  final List<DartObject>? list = object.toListValue();
  if (list == null) {
    final String where = fieldName == null ? '' : ' on field "$fieldName"';
    throw InvalidGenerationSourceError(
      '@A2uiGenProp$where declares calls: but the value is not a const list '
      'of FunctionSpec values the reader can fold.',
    );
  }
  final List<FunctionSpec> specs = <FunctionSpec>[];
  for (final DartObject element in list) {
    final FunctionSpec? spec = functionSpecFromObject(
      element,
      fieldName: fieldName,
    );
    if (spec == null) {
      final String where = fieldName == null ? '' : ' on field "$fieldName"';
      throw InvalidGenerationSourceError(
        '@A2uiGenProp$where declares a calls: entry that is not a const '
        'FunctionSpec the reader can fold (got a null/unresolved spec).',
      );
    }
    specs.add(spec);
  }
  return specs;
}

/// A constant [CallContract] value folded from [object], or null when [object]
/// is absent/null.
///
/// Throws [InvalidGenerationSourceError] when [object] is present but cannot be
/// folded — a declared contract must never silently disappear.
CallContract? callContractFromObject(DartObject? object, {String? fieldName}) {
  if (object == null || object.isNull) return null;
  final bool? allowLiteral = object.getField('allowLiteral')?.toBoolValue();
  final bool? allowBinding = object.getField('allowBinding')?.toBoolValue();
  final bool? allowCall = object.getField('allowCall')?.toBoolValue();
  final bool? additionalProperties = object
      .getField('additionalProperties')
      ?.toBoolValue();
  if (allowLiteral == null ||
      allowBinding == null ||
      allowCall == null ||
      additionalProperties == null) {
    final String where = fieldName == null ? '' : ' on field "$fieldName"';
    throw InvalidGenerationSourceError(
      '@A2uiGenProp$where declares a contract: that the reader cannot fold: '
      'expected a const CallContract with readable allowLiteral/allowBinding/'
      'allowCall/additionalProperties fields.',
    );
  }
  for (final CallContract candidate in const <CallContract>[
    CallContract.callOnly,
    CallContract.literalOrCall,
    CallContract.dynamicValue,
    CallContract.literalOnly,
  ]) {
    if (candidate.allowLiteral == allowLiteral &&
        candidate.allowBinding == allowBinding &&
        candidate.allowCall == allowCall &&
        candidate.additionalProperties == additionalProperties) {
      return candidate;
    }
  }
  final String where = fieldName == null ? '' : ' on field "$fieldName"';
  throw InvalidGenerationSourceError(
    '@A2uiGenProp$where declares a contract: with an unknown CallContract '
    'shape (allowLiteral=$allowLiteral, allowBinding=$allowBinding, '
    'allowCall=$allowCall, additionalProperties=$additionalProperties).',
  );
}

/// A constant [ActionContract] value folded from [object], or null.
ActionContract? actionContractFromObject(DartObject? object) {
  if (object == null || object.isNull) return null;
  final bool? allowEvent = object.getField('allowEvent')?.toBoolValue();
  final bool? allowFunctionCall = object
      .getField('allowFunctionCall')
      ?.toBoolValue();
  if (allowEvent == null || allowFunctionCall == null) return null;
  for (final ActionContract candidate in const <ActionContract>[
    ActionContract.any,
    ActionContract.eventOnly,
  ]) {
    if (candidate.allowEvent == allowEvent &&
        candidate.allowFunctionCall == allowFunctionCall) {
      return candidate;
    }
  }
  return null;
}
