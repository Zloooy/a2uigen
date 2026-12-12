/// Round-trip: enum class → `PropsReader` → `SchemaEmitter` → schema →
/// `PropsClassEmitter` → equivalent enum class, wire values equal in order.
library;

import 'package:a2uigen/src/code_emitter.dart';
import 'package:a2uigen/src/props_class_emitter.dart';
import 'package:a2uigen/src/props_model.dart';
import 'package:a2uigen/src/props_reader.dart';
import 'package:a2uigen/src/schema_emitter.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:collection/collection.dart';
import 'package:flutter_test/flutter_test.dart';

import 'synthetic_library.dart';

// Hand-written enum fixtures

/// Two-member vocabulary.
const String _kTextAlign = '''
/// The `Table` header alignment vocabulary.
enum TextAlign {
  left('left'),
  right('right');

  const TextAlign(this.wire);

  /// The wire spelling this member encodes to and decodes from.
  final String wire;

  String toJson() => wire;

  static TextAlign? fromJson(String? value) => switch (value) {
    'left' => TextAlign.left,
    'right' => TextAlign.right,
    _ => null,
  };
}
''';

/// Seven-member vocabulary — the arity case the deleted wide-`A2uiEnum`
/// workaround existed for.
const String _kMainAxisAlignment = '''
enum MainAxisAlignment {
  start('start'),
  center('center'),
  end('end'),
  spaceBetween('spaceBetween'),
  spaceAround('spaceAround'),
  spaceEvenly('spaceEvenly'),
  stretch('stretch');

  const MainAxisAlignment(this.wire);

  final String wire;

  String toJson() => wire;

  static MainAxisAlignment? fromJson(String? value) => switch (value) {
    'start' => MainAxisAlignment.start,
    'center' => MainAxisAlignment.center,
    'end' => MainAxisAlignment.end,
    'spaceBetween' => MainAxisAlignment.spaceBetween,
    'spaceAround' => MainAxisAlignment.spaceAround,
    'spaceEvenly' => MainAxisAlignment.spaceEvenly,
    'stretch' => MainAxisAlignment.stretch,
    _ => null,
  };
}
''';

// Annotation stand-ins come from the canonical URI via
// [resolveHostWithCanonicalAnnotations]; no `A2uiEnum` any more.

/// `$`-base shells the annotated implementation classes `extend` (the reader
/// validates `$<Pascal>Component`).
const String _kComponentBases = '''
abstract class \$AlignComponent extends ComponentImplementation {}
abstract class \$JustifyComponent extends ComponentImplementation {}
''';

/// Props class the two-member enum is read from, plus its annotated
/// implementation class (the reader's anchor).
const String _kAlignPropsSource = '''
@A2uiGenProps()
abstract class AlignProps({
  @A2uiGenProp(description: 'Header alignment', defaultValue: 'right')
  final TextAlign? align,
}) with _\$AlignProps;

// Stands in for the emitter's part output: the mixin the user class declares.
mixin _\$AlignProps {
  TextAlign? get align;
}

@A2uiGenComponent('Align', allowedChildren: [])
class AlignComponent extends \$AlignComponent {
  const AlignComponent();

  static Widget build(
    BuildContext context,
    A2uiGenNode node,
    AlignProps props,
  ) => throw UnimplementedError();
}
''';

/// Props class the seven-member enum is read from (same shape as
/// [_kAlignPropsSource]).
const String _kJustifyPropsSource = '''
@A2uiGenProps()
abstract class JustifyProps({
  @A2uiGenProp(description: 'Main axis arrangement') final MainAxisAlignment? justify,
}) with _\$JustifyProps;

mixin _\$JustifyProps {
  MainAxisAlignment? get justify;
}

@A2uiGenComponent('Justify', allowedChildren: [])
class JustifyComponent extends \$JustifyComponent {
  const JustifyComponent();

  static Widget build(
    BuildContext context,
    A2uiGenNode node,
    JustifyProps props,
  ) => throw UnimplementedError();
}
''';

/// Wire values, spelled independently of the sources above.
const List<String> kAlignWires = <String>['left', 'right'];
const List<String> kJustifyWires = <String>[
  'start',
  'center',
  'end',
  'spaceBetween',
  'spaceAround',
  'spaceEvenly',
  'stretch',
];

// The round-trip harness

/// One full loop: enum class → `PropsReader` → `SchemaEmitter` →
/// (unbundled) schema → `PropsClassEmitter`.
class _Loop {
  _Loop._({
    required this.enumTypeName,
    required this.model,
    required this.schema,
    required this.emitted,
  });

  final String enumTypeName;

  final PropsModel model;

  /// The unbundled `$ref` wire-form schema.
  final Map<String, Object?> schema;

  /// The props-class source re-emitted from [schema].
  final String emitted;

  /// The `enum <name> { ... }` [emitted] declares (brace-balanced scan).
  String enumDeclaration(String name) {
    final int start = emitted.indexOf('enum $name {');
    expect(
      start,
      isNonNegative,
      reason:
          'the re-emitted source declares no "enum $name" '
          '\n$emitted',
    );
    int depth = 0;
    for (int i = start + 'enum $name'.length; i < emitted.length; i++) {
      if (emitted[i] == '{') {
        depth++;
      } else if (emitted[i] == '}') {
        depth--;
        if (depth == 0) return emitted.substring(start, i + 1);
      }
    }
    fail('unbalanced braces in the "enum $name" declaration:\n$emitted');
  }

  /// The `(member, wire)` pairs of [decl]'s leading constant list only.
  List<(String, String)> members(String decl) {
    final int open = decl.indexOf('{');
    final int semicolon = decl.indexOf(';', open);
    expect(
      semicolon,
      isNonNegative,
      reason: 'the enum declaration has no constant-list terminator ";\n$decl',
    );
    return <(String, String)>[
      for (final RegExpMatch m in RegExp(
        r"([A-Za-z_$][A-Za-z0-9_$]*)\('([^']*)'\)",
      ).allMatches(decl.substring(open + 1, semicolon)))
        (m.group(1)!, m.group(2)!),
    ];
  }
}

/// Empty SDK shells the `build` signature mentions, plus `$`-base shells.
const String _kSdkStandIns =
    '''
class BuildContext {}

class Widget {}

class ChildWidgetBuilder {}

$a2uiBaseStandIns
''';

/// Runs one loop: resolves the stand-ins + [enumSource] + [propsSource] beside
/// the canonical-URI annotations (see [resolveHostWithCanonicalAnnotations]),
/// reads [componentClass], emits, unbundles, and re-emits the props class.
Future<_Loop> _runLoop({
  required String componentName,
  required String componentClass,
  required String enumTypeName,
  required String enumSource,
  required String propsSource,
}) async {
  final LibraryElement library = await resolveHostWithCanonicalAnnotations(
    '$_kSdkStandIns\n$_kComponentBases\n$enumSource\n$propsSource',
    hostUri: 'package:my_app/lib/enum_round_trip.dart',
  );
  final PropsModel model = PropsReader().readProps(
    classNamed(library, componentClass),
  );
  final SchemaEmitter schemaEmitter = SchemaEmitter();
  final Map<String, Object?> markerSchema = schemaEmitter.emit(model);
  // `lastCatalogDefinitions` reports the $defs the LAST emit referenced.
  final Map<String, Object?> schema =
      _unbundle(
            markerSchema,
            schemaEmitter.lastCatalogDefinitions ?? const <String, Object?>{},
          )!
          as Map<String, Object?>;
  final String emitted = PropsClassEmitter().emitComponent(
    componentName: componentName,
    schema: schema,
  );
  return _Loop._(
    enumTypeName: enumTypeName,
    model: model,
    schema: schema,
    emitted: emitted,
  );
}

/// The `properties` map of [schema].
Map<String, Object?> properties(Map<String, Object?> schema) {
  expect(
    schema['properties'],
    isA<Map<String, Object?>>(),
    reason: 'emitted schema has no "properties" map: $schema',
  );
  return schema['properties']! as Map<String, Object?>;
}

/// The property named [name] of [schema], failing when absent.
Map<String, Object?> property(Map<String, Object?> schema, String name) {
  final Map<String, Object?> props = properties(schema);
  expect(
    props.containsKey(name),
    isTrue,
    reason: 'emitted schema has no property "$name": ${props.keys}',
  );
  return props[name]! as Map<String, Object?>;
}

/// The [PropFieldEntry] named [name] on [model], failing when absent.
PropFieldEntry field(PropsModel model, String name) {
  final PropFieldEntry? entry = model.fields
      .where((PropFieldEntry f) => f.name == name)
      .firstOrNull;
  expect(
    entry,
    isNotNull,
    reason:
        'model for "${model.propsClassName}" has no field "$name" '
        '(fields: ${model.fields.map((PropFieldEntry f) => f.name)})',
  );
  return entry!;
}

// _unbundle: replica of a2ui_core's Catalog._unbundleMarkers
// (each test file carries its own replica rather than importing another test
// file)

/// Keywords `Catalog._unbundleMarkers` keeps beside an unwrapped marker.
const Set<String> _annotationKeywords = <String>{
  'description',
  'title',
  'default',
  'deprecated',
  'readOnly',
  'writeOnly',
  'examples',
};

/// Pure-Dart replica of `a2ui_core-0.7.0` `Catalog._unbundleMarkers` plus
/// helpers.
Object? _unbundle(
  Object? node,
  Map<String, Object?> definitions, {
  bool isPropertiesMap = false,
}) {
  if (node is List) {
    return <Object?>[
      for (final Object? item in node) _unbundle(item, definitions),
    ];
  }
  if (node is! Map) return node;
  if (!isPropertiesMap) {
    final Object? marker = node['commonTypesRef'];
    if (marker is String) {
      return <String, Object?>{
        r'$ref': _externalRef(marker),
        for (final MapEntry<Object?, Object?> entry in node.entries)
          if (_annotationKeywords.contains(entry.key))
            entry.key! as String: _deepCopy(entry.value),
      };
    }
    final Object? catalogDefMarker = node['catalogDefRef'];
    if (catalogDefMarker is String) {
      final Map<String, Object?>? targetDef = _lookupDef(
        catalogDefMarker,
        definitions,
      );
      return <String, Object?>{
        r'$ref': catalogDefMarker,
        for (final MapEntry<Object?, Object?> entry in node.entries)
          if (_annotationKeywords.contains(entry.key) &&
              (targetDef == null ||
                  !_jsonEquals(entry.value, targetDef[entry.key])))
            entry.key! as String: _deepCopy(entry.value),
      };
    }
  }
  return <String, Object?>{
    for (final MapEntry<Object?, Object?> entry in node.entries)
      entry.key! as String: _unbundle(
        entry.value,
        definitions,
        isPropertiesMap: !isPropertiesMap && entry.key == 'properties',
      ),
  };
}

String _externalRef(String ref) {
  final int hash = ref.indexOf('#');
  return hash == -1 ? ref : 'common_types.json${ref.substring(hash)}';
}

/// The message expression one enum field's unknown-wire check carries: the raw
/// wire local is concatenated into the message, never the decoded enum. Step 5
/// (П11) changes how the check fails, not what it says.
String _enumWireMessage(String label, String wireLocal, String enumType) =>
    "'$label: ' + $wireLocal + ' is not a $enumType value'";

/// The release-safe hard fail Step 5 (П11) pins: `throw FormatException(<message>)`
/// (FormatException is this package's bad data exception). Whitespace-tolerant
/// around the parentheses, the trailing comma, and the `+` operands, so dart
/// format may wrap the statement either way. Mirrors the helper of the same shape
/// in `code_emitter_test.dart`.
RegExp _enumHardFail(
  String label,
  String wireLocal,
  String enumType,
) => RegExp(
      'throw\\s+FormatException\\(\\s*'
      "'${RegExp.escape('$label: ')}'\\s*\\+\\s*"
      '$wireLocal\\s*\\+\\s*'
      "' ${RegExp.escape('is not a $enumType value')}'"
      '\\s*,?\\s*\\)\\s*;',
    );

/// The shape Step 5 (П11) REMOVES: an `assert(...)` statement carrying the enum
/// unknown-wire message. `[^;]*` cannot cross a statement boundary, so this never
/// matches a `throw`. An assert is stripped in a release build — the defect.
RegExp _enumAssertCheck(String enumType) => RegExp(
      "assert\\([^;]*is not a ${RegExp.escape(enumType)} value'",
    );

Map<String, Object?>? _lookupDef(String ref, Map<String, Object?> defs) {
  if (!ref.startsWith(r'#/$defs/')) return null;
  final String tail = ref.substring(8);
  if (tail.contains('/')) return null;
  final String defName = tail.replaceAll('~1', '/').replaceAll('~0', '~');
  final Object? target = defs[defName];
  if (target is! Map) return null;
  return target.cast<String, Object?>();
}

Object? _deepCopy(Object? value) {
  if (value is Map) {
    return <String, Object?>{
      for (final MapEntry<Object?, Object?> entry in value.entries)
        entry.key! as String: _deepCopy(entry.value),
    };
  }
  if (value is List) {
    return <Object?>[for (final Object? item in value) _deepCopy(item)];
  }
  return value;
}

bool _jsonEquals(Object? a, Object? b) {
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final MapEntry<Object?, Object?> entry in a.entries) {
      if (!b.containsKey(entry.key) ||
          !_jsonEquals(entry.value, b[entry.key])) {
        return false;
      }
    }
    return true;
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (!_jsonEquals(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}

// Tests

void main() {
  group('enum class → reader → schema → CLI → enum class', () {
    late final _Loop align;

    setUpAll(() async {
      align = await _runLoop(
        componentName: 'Align',
        componentClass: 'AlignComponent',
        enumTypeName: 'TextAlign',
        enumSource: _kTextAlign,
        propsSource: _kAlignPropsSource,
      );
    });

    test('the forward half reads the hand-written enum class and the schema '
        'carries its wire values in order', () {
      // Stage A/B acceptance: the reader folds wire values from the const
      // constructor + String field, and the schema keeps them.
      final PropFieldEntry alignField = field(align.model, 'align');
      expect(alignField.kind, PropFieldKind.enumerated);
      expect(alignField.enumTypeName, 'TextAlign');
      expect(alignField.enumWireValues, kAlignWires);

      expect(
        property(align.schema, 'align')['enum'],
        kAlignWires,
        reason:
            'the schema enum list must equal the original wire values, '
            'in order',
      );
      expect(property(align.schema, 'align')['type'], 'string');
      expect(property(align.schema, 'align')['default'], 'right');
    });

    test('the CLI re-emits an enum class whose wire values equal the '
        'originals in order', () {
      // Stage C acceptance: RED until props_class_emitter.dart emits the
      // enum-class declaration.
      expect(
        align.emitted,
        contains('enum AlignPropsAlignChoice {'),
        reason:
            'the CLI names the enum class it declares '
            '<Pascal(base)><Pascal(field)>Choice',
      );
      final String decl = align.enumDeclaration('AlignPropsAlignChoice');
      expect(
        align.members(decl).map(((String, String) m) => m.$2).toList(),
        kAlignWires,
        reason:
            'the re-emitted wire values must equal the originals in '
            'order',
      );
      expect(decl, contains('const AlignPropsAlignChoice(this.wire);'));
      expect(decl, contains('final String wire;'));
      expect(
        RegExp(r'String\s+toJson\(\)\s*=>\s*wire\s*;').hasMatch(decl),
        isTrue,
      );
      expect(
        decl,
        contains('static AlignPropsAlignChoice? fromJson(String? value)'),
      );
      for (final String wire in kAlignWires) {
        expect(
          decl,
          contains("'$wire' => AlignPropsAlignChoice."),
          reason: 'fromJson must carry one arm per wire value',
        );
      }
      expect(RegExp(r'_\s*=>\s*null').hasMatch(decl), isTrue);
      expect(align.emitted, contains('AlignPropsAlignChoice? align'));
    });

    test('the re-emitted enum class reads back through PropsReader with the '
        'same wire values', () async {
      // The re-emitted file must satisfy the reader's structural contract.
      // Same stand-ins props_class_emitter_test.dart's harness uses.
      const String refStandIns =
          '''
class A2uiGenNodeRef {}

class A2uiGenActionRef {}

class BuildContext {}

class Widget {}

class ChildWidgetBuilder {}

$a2uiBaseStandIns

abstract class \$AlignComponent extends ComponentImplementation {}

// The CLI's emitted props class declares the generated mixin; it is not part
// of the CLI output, so the read-back harness stands in for it.
mixin _\$AlignProps {
  AlignPropsAlignChoice? get align;
}

// The unified annotated implementation class: the reader's anchor is
// the annotated class, and it locates the static `build` method whose props
// parameter names the CLI's emitted `AlignProps`.
@A2uiGenComponent('Align', allowedChildren: [])
class AlignComponent extends \$AlignComponent {
  const AlignComponent();

  static Widget build(
    BuildContext context,
    A2uiGenNode node,
    AlignProps props,
  ) => throw UnimplementedError();
}
''';
      final LibraryElement library = await resolveHostWithCanonicalAnnotations(
        '$_kSdkStandIns\n$refStandIns\n${align.emitted}',
        hostUri: 'package:my_app/lib/align_readback.dart',
      );
      final PropsModel model = PropsReader().readProps(
        classNamed(library, 'AlignComponent'),
      );
      final PropFieldEntry reRead = field(model, 'align');
      expect(reRead.kind, PropFieldKind.enumerated);
      expect(reRead.enumTypeName, 'AlignPropsAlignChoice');
      expect(
        reRead.enumWireValues,
        kAlignWires,
        reason:
            'the wire list must survive the full loop unchanged and in '
            'order',
      );
      expect(
        reRead.defaultValue,
        'right',
        reason: 'the schema default survives the loop too',
      );
    });

    test('a seven-member enum survives the loop with no arity note', () async {
      // Stage C acceptance: the deleted five-slot workaround must not return.
      final _Loop justify = await _runLoop(
        componentName: 'Justify',
        componentClass: 'JustifyComponent',
        enumTypeName: 'MainAxisAlignment',
        enumSource: _kMainAxisAlignment,
        propsSource: _kJustifyPropsSource,
      );
      expect(
        property(justify.schema, 'justify')['enum'],
        kJustifyWires,
        reason: 'the forward half already keeps all seven values (Stage B)',
      );

      final String decl = justify.enumDeclaration('JustifyPropsJustifyChoice');
      expect(
        justify.members(decl).map(((String, String) m) => m.$2).toList(),
        kJustifyWires,
        reason: 'all seven wire values must be re-emitted, in order',
      );
      expect(justify.emitted, isNot(contains('note:')));
      expect(justify.emitted, isNot(contains('wide')));
      expect(justify.emitted, isNot(contains('five slots')));
      expect(justify.emitted, isNot(contains('A2uiEnum')));
    });
  });

  group('enum-typed function argument → decoder → fromJson', () {
    // The function route: an enum-typed argument round-trips through the
    // generated decoder, which calls the hand-written `TextAlign.fromJson`.
    const String textAlignSource =
        '''
$a2uiFunctionSdkStandIns
$a2uiSchemaMarkerStandIns
$a2uiBaseStandIns
$_kTextAlign

enum A2uiReturnType {
  string,
  number,
  boolean,
  array,
  object,
  validationResult,
  any,
  void_,
}

enum AllowedCallers {
  rendererOnly,
  agentOnly,
  rendererOrAgent,
}

abstract class \$AlignTextFunction extends FunctionImplementation {}

@A2uiGenFunction('alignText', returnType: A2uiReturnType.string)
class AlignTextFunction extends \$AlignTextFunction {
  const AlignTextFunction();

  static String call(AlignArgs args, DataContext context) =>
      throw UnimplementedError();
}

@A2uiGenProps()
abstract class AlignArgs({
  @A2uiGenProp(description: 'Header alignment') final TextAlign? align,
}) with _\$AlignArgs;

mixin _\$AlignArgs {
  TextAlign? get align;
}
''';

    test('the reader folds the enum wire values off the args class and the '
        'generated decoder calls <Enum>.fromJson over the raw cast', () async {
      final LibraryElement library =
          await resolveHostWithCanonicalAnnotationsWithoutCoreEnums(
            textAlignSource,
            hostUri: 'package:my_app/lib/align_text_function.dart',
          );
      final FunctionModel model = PropsReader().readFunction(
        classNamed(library, 'AlignTextFunction'),
      );
      // Forward half: the four-part contract recognizes the hand-written enum.
      final PropFieldEntry align = model.fields
          .where((PropFieldEntry f) => f.name == 'align')
          .firstOrNull!;
      expect(align.kind, PropFieldKind.enumerated);
      expect(align.enumTypeName, 'TextAlign');
      expect(align.enumWireValues, kAlignWires);
      expect(align.enumMemberNames, <String>['left', 'right']);

      // Decoder half: the raw-map recipe calls the hand-written enum's decode
      // half verbatim over the raw String cast.
      final String decoder = CodeEmitter().emitFunction(model);
      expect(
        decoder,
        contains("align: TextAlign.fromJson(raw['align'] as String?),"),
        reason:
            'the generated decoder must decode the enum through the '
            'hand-written fromJson over the raw cast',
      );
      // Nothing is generated for the enum class itself.
      expect(decoder, isNot(contains('Choice')));
      expect(decoder, isNot(contains('fromString')));
      expect(decoder, isNot(contains('enum ')));
    });
  });

  // The unknown-wire-value check in the generated decoder.
  //
  // These pins are text-level, not executable: this file never runs generated
  // decoder code — every decoder assertion here (and in
  // `code_emitter_test.dart`) is a string from `CodeEmitter.emitFunction` /
  // `emitComponent`. The executable `throwsA(isA<FormatException>())` form is
  // the app-side widget test's job; a generator-side executable pin would need
  // a build_runner-generated decoder artifact.
  //
  // Step 5 (П11): the check is a release-safe `throw FormatException`, not an
  // `assert` — an assert is stripped in release, where an unknown present wire
  // value would silently decode to null.

  group('the unknown-wire-value hard fail in the generated decoder', () {
    // The alignText fixture plus a field-level opt-out sibling. The
    // `validate: false` shapes are not in the published canonical stand-ins, so
    // this fixture registers its own canonical-URI file (same shapes
    // `synthetic_library.dart` ships as [a2uiComponentValidateStandIn] /
    // [a2uiPropValidateStandIn]) instead of [kCanonicalAnnotationStandIns].
    const String alignSource =
        '''
$a2uiFunctionSdkStandIns
$a2uiSchemaMarkerStandIns
$a2uiBaseStandIns
$_kTextAlign

enum A2uiReturnType {
  string,
  number,
  boolean,
  array,
  object,
  validationResult,
  any,
  void_,
}

enum AllowedCallers {
  rendererOnly,
  agentOnly,
  rendererOrAgent,
}

abstract class \$AlignTextFunction extends FunctionImplementation {}

@A2uiGenFunction('alignText', returnType: A2uiReturnType.string)
class AlignTextFunction extends \$AlignTextFunction {
  const AlignTextFunction();

  static String call(AlignArgs args, DataContext context) =>
      throw UnimplementedError();
}

@A2uiGenProps()
abstract class AlignArgs({
  @A2uiGenProp(description: 'Header alignment') final TextAlign? align,
  @A2uiGenProp(description: 'Header alignment', validate: false)
  final TextAlign? looseAlign,
}) with _\$AlignArgs;

mixin _\$AlignArgs {
  TextAlign? get align;
  TextAlign? get looseAlign;
}
''';

    test('a validated enum field hard-fails an unknown wire value; an '
        'opted-out field carries none', () async {
      final LibraryElement library = await resolveSyntheticLibraryWith(
        <SyntheticFile>[
          const SyntheticFile(
            kA2uiAnnotationCanonicalUri,
            kValidateCarryingAnnotationStandInsWithoutCoreEnums,
          ),
          const SyntheticFile(
            kA2uiGenNodeCanonicalUri,
            kCanonicalA2uiGenNodeStandIn,
          ),
          const SyntheticFile(
            'package:a2uigen_annotation/a2uigen_annotation.dart',
            kCanonicalAnnotationBarrelWithoutCoreEnums,
          ),
          SyntheticFile(
            'package:my_app/lib/align_text_validate.dart',
            alignSource,
            importsCanonicalAnnotations: true,
          ),
        ],
        entryUri: 'package:my_app/lib/align_text_validate.dart',
        fullyResolveAllFiles: true,
      );
      final FunctionModel model = PropsReader().readFunction(
        classNamed(library, 'AlignTextFunction'),
      );
      final String decoder = CodeEmitter().emitFunction(model);

      // The validated field: decode through fromJson, then hard-fail an unknown
      // wire value with the pinned message. Executing it needs the compiled
      // decoder.
      expect(
        decoder,
        contains("TextAlign.fromJson(raw['align'] as String?)"),
        reason: 'the enum decodes through the hand-written fromJson',
      );
      expect(
        decoder,
        contains(_enumHardFail('alignText.align', 'alignWire', 'TextAlign')),
        reason: 'the unknown-wire check throws — it must survive a release '
            'build, where an assert is stripped',
      );
      expect(
        decoder,
        isNot(contains(_enumAssertCheck('TextAlign'))),
        reason: 'the enum unknown-value check must not ride an assert',
      );
      expect(
        decoder,
        contains("alignWire != 'null'"),
        reason: 'the check still fires only on a PRESENT-but-unknown wire '
            'value; an absent one stays null',
      );
      expect(
        decoder,
        contains(
          _enumWireMessage('alignText.align', 'alignWire', 'TextAlign'),
        ),
        reason:
            'the message is \'<function>.<field>: \' + <wire local> + '
            '\' is not a <Enum> value\' — the wire value is the raw string read',
      );

      // The opted-out field: no check at all — today's fallback is kept.
      expect(
        decoder,
        contains(
          "looseAlign: TextAlign.fromJson(raw['looseAlign'] as String?),",
        ),
        reason: 'the plain recipe survives untouched',
      );
      // Exactly one enum check: the validated field's.
      expect(
        'alignText.align: '.allMatches(decoder).length,
        1,
        reason: 'exactly one enum check: the validated field\'s',
      );
    });
  });
}
