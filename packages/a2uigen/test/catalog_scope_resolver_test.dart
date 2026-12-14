/// S2.5 — catalog scope and resolver: the END-TO-END acceptance of D9's
/// catalog-level codecs and the cross-catalog consistency check.
///
/// What is wired (and pinned here):
///
/// * `@A2uiGenCatalog(codecs:)` (D9 level 2) resolves the matching fields of
///   EVERY component (and function args class) the catalog registers —
///   `PropsGenerator._readCatalog` → `_checkCatalogCodecConsistency` →
///   `CodecRegistry.checkCatalogConsistencyByTypeKey`.
/// * A props class that resolves a type differently in two catalogs it is
///   registered in is a build error naming the type and both catalogs
///   (D9 verbatim). The shared `seenByOwner` state lives in
///   `PropsGenerator.generateLibrary`, so the conflict only fires through a
///   whole-library generation — a lone `resolveCatalog` of either catalog
///   passes (pinned as its own case).
/// * A narrower level overrides a wider one end-to-end: a props-class codec
///   (level 3) and a field codec (level 4) beat the catalog codec in every
///   catalog, so the same props class can sit in a codec-declaring and a
///   codec-free catalog without conflict.
///
/// The codec-bearing field type is a structural ENUM (`TextSize`): the 0.4.0
/// classifier rejects any other custom class outright (`unknownType`), while an
/// enum classifies and normally resolves to the D11 generated codec
/// (`generated codec textSizeCodec for TextSize`) — the identity a level-2
/// override visibly replaces. A direct-API pin of these messages lives in
/// `codec_registry_test.dart` group 10; these tests drive the real generator
/// over a real-package fixture (`support/analyzer_harness.dart`).
library;

import 'dart:io' as io;

import 'package:a2uigen/src/props_generator.dart' show PropsGenerator;
import 'package:analyzer/dart/element/element.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:source_gen/source_gen.dart' show InvalidGenerationSourceError;

import 'support/analyzer_harness.dart';

// -----------------------------------------------------------------------------
// The fixture sources
// -----------------------------------------------------------------------------

/// Shared declarations: the SDK shells and the `TextSize` enum recognized
/// structurally (const constructor, one `String` field, `String toJson()`,
/// `static TextSize? fromJson(String?)`).
const String _kSharedSource = r'''
import 'package:a2uigen_annotation/a2uigen_annotation.dart';

class BuildContext {}

class Widget {}

/// The plain-named context type the `@A2uiGenFunction` class's `call` method's
/// second positional parameter must be — recognized by *declared name*.
class DataContext {}

/// The enum the scenario props fields carry: normally resolved to the D11
/// generated `textSizeCodec`, overridable by a registered codec.
enum TextSize {
  small('small'),
  large('large');

  const TextSize(this.wire);

  final String wire;

  String toJson() => wire;

  static TextSize? fromJson(String? value) => switch (value) {
    'small' => TextSize.small,
    'large' => TextSize.large,
    _ => null,
  };
}
''';

/// The one-codecs-two-catalogs case: both `@A2uiGenCatalog` definitions
/// register the SAME two components and the SAME function, and BOTH declare
/// `codecs: [compactSizeCodec]`. The level-2 codec is the only registration
/// covering the components' (and args') `TextSize` fields other than the
/// D11 generated fallback, and it applies to all three owners in both
/// catalogs — the identities agree, so the library generates.
const String _kTwoComponentsSource = r'''
import 'package:a2uigen_annotation/a2uigen_annotation.dart';
import 'package:my_app/shared.dart';

/// A user leaf codec for `TextSize` (D9 level 2 entry).
final class CompactSizeCodec extends A2uiCodec<TextSize> {
  const CompactSizeCodec();

  @override
  final Map<String, Object?> schema = const <String, Object?>{
    'type': 'string',
    'enum': <Object?>['small', 'large'],
    'x-compact': true,
  };

  @override
  TextSize? decode(Object? raw, A2uiCodecContext ctx) =>
      TextSize.fromJson(raw as String?);

  @override
  Object? encode(TextSize value, A2uiCodecContext ctx) => value.wire;
}

const CompactSizeCodec compactSizeCodec = CompactSizeCodec();

abstract class $TwoPanelComponent extends ComponentImplementation {}

@A2uiGenProps()
abstract class TwoPanelProps({
  /// Heading
  @A2uiGenProp() required final String? title,
  /// Text size
  @A2uiGenProp() final TextSize? size,
}) with $TwoPanelProps;

mixin $TwoPanelProps {
  String? get title;
  TextSize? get size;
}

@A2uiGenComponent('TwoPanel', allowedChildren: [])
class TwoPanelComponent extends $TwoPanelComponent {
  const TwoPanelComponent();

  static const ComponentSpec spec = ComponentSpec(
    'TwoPanel',
    <String, Object?>{'type': 'object'},
    allowedChildren: <String>[],
  );

  static Widget build(BuildContext context, A2uiGenNode node, TwoPanelProps props) =>
      throw UnimplementedError();
}

/// A props class with NO codec-requiring field — the control for the negative
/// assertions below: its chunk legitimately carries neither codec spelling.
abstract class $PlainPanelComponent extends ComponentImplementation {}

@A2uiGenProps()
abstract class PlainPanelProps({
  /// Heading
  @A2uiGenProp() required final String? title,
}) with $PlainPanelProps;

mixin $PlainPanelProps {
  String? get title;
}

@A2uiGenComponent('PlainPanel', allowedChildren: [])
class PlainPanelComponent extends $PlainPanelComponent {
  const PlainPanelComponent();

  static const ComponentSpec spec = ComponentSpec(
    'PlainPanel',
    <String, Object?>{'type': 'object'},
    allowedChildren: <String>[],
  );

  static Widget build(BuildContext context, A2uiGenNode node, PlainPanelProps props) =>
      throw UnimplementedError();
}

/// The SECOND codec-covered component: its `size` field sits after the first
/// component's (and after the uncodec'd control's) in declaration order, so
/// the per-owner assertions below prove level 2 reached the SECOND component,
/// not just the first.
abstract class $TwoCardComponent extends ComponentImplementation {}

@A2uiGenProps()
abstract class TwoCardProps({
  /// Text size
  @A2uiGenProp() final TextSize? size,
}) with $TwoCardProps;

mixin $TwoCardProps {
  TextSize? get size;
}

@A2uiGenComponent('TwoCard', allowedChildren: [])
class TwoCardComponent extends $TwoCardComponent {
  const TwoCardComponent();

  static const ComponentSpec spec = ComponentSpec(
    'TwoCard',
    <String, Object?>{'type': 'object'},
    allowedChildren: <String>[],
  );

  static Widget build(BuildContext context, A2uiGenNode node, TwoCardProps props) =>
      throw UnimplementedError();
}

@A2uiGenProps()
abstract class TwoGreetArgs({
  /// Text size
  @A2uiGenProp() final TextSize? size,
}) with $TwoGreetArgs;

mixin $TwoGreetArgs {
  TextSize? get size;
}

@A2uiGenFunction('twoGreet', returnType: A2uiReturnType.string)
class TwoGreetFunction extends $TwoGreetFunction {
  const TwoGreetFunction();

  static const FunctionSpec spec = FunctionSpec(
    'twoGreet',
    <String, Object?>{'type': 'object'},
    returnType: A2uiReturnType.string,
  );

  static String call(TwoGreetArgs args, DataContext context) =>
      throw UnimplementedError();
}

@A2uiGenCatalog(
  id: 'two-alpha',
  components: [TwoPanelComponent.spec, PlainPanelComponent.spec, TwoCardComponent.spec],
  functions: [TwoGreetFunction.spec],
  codecs: <A2uiCodec<Object?>>[compactSizeCodec],
)
class TwoAlphaCatalogDefinition {}

@A2uiGenCatalog(
  id: 'two-beta',
  components: [TwoPanelComponent.spec, PlainPanelComponent.spec, TwoCardComponent.spec],
  functions: [TwoGreetFunction.spec],
  codecs: <A2uiCodec<Object?>>[compactSizeCodec],
)
class TwoBetaCatalogDefinition {}
''';

/// The conflict case: both catalogs register the same owners, but catalog
/// ALPHA resolves `TextSize` to [compactSizeCodec] while catalog BETA resolves
/// it to [roomySizeCodec] — the D9 cross-catalog build error.
const String _kConflictSource = r'''
import 'package:a2uigen_annotation/a2uigen_annotation.dart';
import 'package:my_app/shared.dart';

/// A user leaf codec for `TextSize` (D9 level 2 entry).
final class CompactSizeCodec extends A2uiCodec<TextSize> {
  const CompactSizeCodec();

  @override
  final Map<String, Object?> schema = const <String, Object?>{
    'type': 'string',
    'enum': <Object?>['small', 'large'],
    'x-compact': true,
  };

  @override
  TextSize? decode(Object? raw, A2uiCodecContext ctx) =>
      TextSize.fromJson(raw as String?);

  @override
  Object? encode(TextSize value, A2uiCodecContext ctx) => value.wire;
}

const CompactSizeCodec compactSizeCodec = CompactSizeCodec();

/// A DIFFERENT codec for the same type — the conflicting level-2 entry.
final class RoomySizeCodec extends A2uiCodec<TextSize> {
  const RoomySizeCodec();

  @override
  final Map<String, Object?> schema = const <String, Object?>{
    'type': 'string',
    'enum': <Object?>['large', 'small'],
    'x-roomy': true,
  };

  @override
  TextSize? decode(Object? raw, A2uiCodecContext ctx) =>
      TextSize.fromJson(raw as String?);

  @override
  Object? encode(TextSize value, A2uiCodecContext ctx) => value.wire;
}

const RoomySizeCodec roomySizeCodec = RoomySizeCodec();

abstract class $ConfPanelComponent extends ComponentImplementation {}

@A2uiGenProps()
abstract class ConfPanelProps({
  /// Text size
  @A2uiGenProp() final TextSize? size,
}) with $ConfPanelProps;

mixin $ConfPanelProps {
  TextSize? get size;
}

@A2uiGenComponent('ConfPanel', allowedChildren: [])
class ConfPanelComponent extends $ConfPanelComponent {
  const ConfPanelComponent();

  static const ComponentSpec spec = ComponentSpec(
    'ConfPanel',
    <String, Object?>{'type': 'object'},
    allowedChildren: <String>[],
  );

  static Widget build(BuildContext context, A2uiGenNode node, ConfPanelProps props) =>
      throw UnimplementedError();
}

abstract class $ConfCardComponent extends ComponentImplementation {}

@A2uiGenProps()
abstract class ConfCardProps({
  /// Text size
  @A2uiGenProp() final TextSize? size,
}) with $ConfCardProps;

mixin $ConfCardProps {
  TextSize? get size;
}

@A2uiGenComponent('ConfCard', allowedChildren: [])
class ConfCardComponent extends $ConfCardComponent {
  const ConfCardComponent();

  static const ComponentSpec spec = ComponentSpec(
    'ConfCard',
    <String, Object?>{'type': 'object'},
    allowedChildren: <String>[],
  );

  static Widget build(BuildContext context, A2uiGenNode node, ConfCardProps props) =>
      throw UnimplementedError();
}

@A2uiGenCatalog(
  id: 'conflict-alpha',
  components: [ConfPanelComponent.spec, ConfCardComponent.spec],
  codecs: <A2uiCodec<Object?>>[compactSizeCodec],
)
class ConflictAlphaCatalogDefinition {}

@A2uiGenCatalog(
  id: 'conflict-beta',
  components: [ConfPanelComponent.spec, ConfCardComponent.spec],
  codecs: <A2uiCodec<Object?>>[roomySizeCodec],
)
class ConflictBetaCatalogDefinition {}
''';

/// The half-applied case: only ONE of the two catalogs declares the codec, so
/// the other resolves `TextSize` to the D11 generated constant — a differing
/// identity, therefore the same cross-catalog error, with the
/// provided-vs-generated pair of identities in the message. The message content
/// is what PROVES the level-2 codec was applied to the component fields: the
/// `codec compactSizeCodec for TextSize` identity cannot exist unless the
/// catalog codec resolved those fields.
const String _kHalfAppliedSource = r'''
import 'package:a2uigen_annotation/a2uigen_annotation.dart';
import 'package:my_app/shared.dart';

/// A user leaf codec for `TextSize` (D9 level 2 entry).
final class CompactSizeCodec extends A2uiCodec<TextSize> {
  const CompactSizeCodec();

  @override
  final Map<String, Object?> schema = const <String, Object?>{
    'type': 'string',
    'enum': <Object?>['small', 'large'],
    'x-compact': true,
  };

  @override
  TextSize? decode(Object? raw, A2uiCodecContext ctx) =>
      TextSize.fromJson(raw as String?);

  @override
  Object? encode(TextSize value, A2uiCodecContext ctx) => value.wire;
}

const CompactSizeCodec compactSizeCodec = CompactSizeCodec();

abstract class $HalfPanelComponent extends ComponentImplementation {}

@A2uiGenProps()
abstract class HalfPanelProps({
  /// Text size
  @A2uiGenProp() final TextSize? size,
}) with $HalfPanelProps;

mixin $HalfPanelProps {
  TextSize? get size;
}

@A2uiGenComponent('HalfPanel', allowedChildren: [])
class HalfPanelComponent extends $HalfPanelComponent {
  const HalfPanelComponent();

  static const ComponentSpec spec = ComponentSpec(
    'HalfPanel',
    <String, Object?>{'type': 'object'},
    allowedChildren: <String>[],
  );

  static Widget build(BuildContext context, A2uiGenNode node, HalfPanelProps props) =>
      throw UnimplementedError();
}

@A2uiGenCatalog(
  id: 'half-codecs',
  components: [HalfPanelComponent.spec],
  codecs: <A2uiCodec<Object?>>[compactSizeCodec],
)
class HalfCodecsCatalogDefinition {}

@A2uiGenCatalog(
  id: 'half-plain',
  components: [HalfPanelComponent.spec],
)
class HalfPlainCatalogDefinition {}
''';

/// The narrower-level case: the catalog codecs (level 2) are overridden —
/// `NarrowPanelProps` registers a props-class codec (level 3) for `TextSize`,
/// and the function args field carries a field codec (level 4). One catalog
/// declares `compactSizeCodec` at level 2, the other declares NO codecs, yet
/// every owner resolves to the SAME narrower-level codec in both catalogs, so
/// the library generates. Without the override rule the two catalogs would
/// disagree (level 2 vs level 3/4, or level 3/4 vs generated) and throw.
const String _kNarrowLevelSource = r'''
import 'package:a2uigen_annotation/a2uigen_annotation.dart';
import 'package:my_app/shared.dart';

/// A user leaf codec for `TextSize` (D9 level 2 entry).
final class CompactSizeCodec extends A2uiCodec<TextSize> {
  const CompactSizeCodec();

  @override
  final Map<String, Object?> schema = const <String, Object?>{
    'type': 'string',
    'enum': <Object?>['small', 'large'],
    'x-compact': true,
  };

  @override
  TextSize? decode(Object? raw, A2uiCodecContext ctx) =>
      TextSize.fromJson(raw as String?);

  @override
  Object? encode(TextSize value, A2uiCodecContext ctx) => value.wire;
}

const CompactSizeCodec compactSizeCodec = CompactSizeCodec();

/// A DIFFERENT codec for the same type — the props-level (3) override.
final class RoomySizeCodec extends A2uiCodec<TextSize> {
  const RoomySizeCodec();

  @override
  final Map<String, Object?> schema = const <String, Object?>{
    'type': 'string',
    'enum': <Object?>['large', 'small'],
    'x-roomy': true,
  };

  @override
  TextSize? decode(Object? raw, A2uiCodecContext ctx) =>
      TextSize.fromJson(raw as String?);

  @override
  Object? encode(TextSize value, A2uiCodecContext ctx) => value.wire;
}

const RoomySizeCodec roomySizeCodec = RoomySizeCodec();

abstract class $NarrowPanelComponent extends ComponentImplementation {}

@A2uiGenProps(codecs: <A2uiCodec<Object?>>[roomySizeCodec])
abstract class NarrowPanelProps({
  /// Text size
  @A2uiGenProp() final TextSize? size,
}) with $NarrowPanelProps;

mixin $NarrowPanelProps {
  TextSize? get size;
}

@A2uiGenComponent('NarrowPanel', allowedChildren: [])
class NarrowPanelComponent extends $NarrowPanelComponent {
  const NarrowPanelComponent();

  static const ComponentSpec spec = ComponentSpec(
    'NarrowPanel',
    <String, Object?>{'type': 'object'},
    allowedChildren: <String>[],
  );

  static Widget build(
    BuildContext context,
    A2uiGenNode node,
    NarrowPanelProps props,
  ) => throw UnimplementedError();
}

abstract class $NarrowGreetFunction extends FunctionImplementation {}

@A2uiGenProps()
abstract class NarrowGreetArgs({
  /// Text size
  @A2uiGenProp(codec: compactSizeCodec)
  final TextSize? size,
}) with $NarrowGreetArgs;

mixin $NarrowGreetArgs {
  TextSize? get size;
}

@A2uiGenFunction('narrowGreet', returnType: A2uiReturnType.string)
class NarrowGreetFunction extends $NarrowGreetFunction {
  const NarrowGreetFunction();

  static const FunctionSpec spec = FunctionSpec(
    'narrowGreet',
    <String, Object?>{'type': 'object'},
    returnType: A2uiReturnType.string,
  );

  static String call(NarrowGreetArgs args, DataContext context) =>
      throw UnimplementedError();
}

@A2uiGenCatalog(
  id: 'narrow-wide',
  components: [NarrowPanelComponent.spec],
  functions: [NarrowGreetFunction.spec],
  codecs: <A2uiCodec<Object?>>[compactSizeCodec],
)
class NarrowWideCatalogDefinition {}

@A2uiGenCatalog(
  id: 'narrow-plain',
  components: [NarrowPanelComponent.spec],
  functions: [NarrowGreetFunction.spec],
)
class NarrowPlainCatalogDefinition {}
''';

// -----------------------------------------------------------------------------
// Helpers
// -----------------------------------------------------------------------------

/// Runs [body], requires an [InvalidGenerationSourceError], and returns it.
InvalidGenerationSourceError expectBuildError(
  void Function() body, {
  required String expecting,
}) {
  Object? thrown;
  try {
    body();
  } on Object catch (error) {
    thrown = error;
  }
  expect(
    thrown,
    isA<InvalidGenerationSourceError>(),
    reason:
        'expected an InvalidGenerationSourceError for $expecting, got $thrown',
  );
  return thrown! as InvalidGenerationSourceError;
}

/// Asserts [error]'s message contains every fragment in [fragments].
void expectMessage(InvalidGenerationSourceError error, List<String> fragments) {
  for (final String fragment in fragments) {
    expect(
      error.message,
      contains(fragment),
      reason: 'the message must contain "$fragment": ${error.message}',
    );
  }
}

/// The `@A2uiGenCatalog` definition class named [className] in [library].
InterfaceElement catalogDefinition(LibraryElement library, String className) {
  final InterfaceElement? klass = library.getClass(className);
  expect(
    klass,
    isNotNull,
    reason: 'the fixture library declares no $className class',
  );
  return klass!;
}

void main() {
  late final LibraryElement twoLibrary;
  late final LibraryElement conflictLibrary;
  late final LibraryElement halfLibrary;
  late final LibraryElement narrowLibrary;

  setUpAll(() async {
    final io.Directory project = writeRealPackageProject(<String, String>{
      'lib/shared.dart': _kSharedSource,
      'lib/two_components.dart': _kTwoComponentsSource,
      'lib/conflict.dart': _kConflictSource,
      'lib/half_applied.dart': _kHalfAppliedSource,
      'lib/narrow_levels.dart': _kNarrowLevelSource,
    });
    twoLibrary = await resolveProjectLibrary(
      project.path,
      'lib/two_components.dart',
    );
    conflictLibrary = await resolveProjectLibrary(
      project.path,
      'lib/conflict.dart',
    );
    halfLibrary = await resolveProjectLibrary(
      project.path,
      'lib/half_applied.dart',
    );
    narrowLibrary = await resolveProjectLibrary(
      project.path,
      'lib/narrow_levels.dart',
    );
  });

  // =========================================================================
  // 1. Acceptance: the catalog codec (level 2) applies to the fields of the
  //    two components (and the args class) both catalogs register.
  // =========================================================================

  group('catalog codec applied to two components (S2.5, D9 level 2)', () {
    test('one catalog-level codec covers the TextSize fields of both '
        'components and the function args in both catalogs', () {
      late final String generated;
      expect(
        () => generated = PropsGenerator().generateLibrary(twoLibrary),
        returnsNormally,
        reason:
            'compactSizeCodec is registered at the catalog level in BOTH '
            'catalogs, so TextSize resolves to the same identity for every '
            'owner (TwoPanelProps, TwoCardProps, TwoGreetArgs) in every '
            'catalog — the cross-catalog check must pass',
      );
      expect(
        generated,
        contains('a2uiTwoAlphaCatalogComponents'),
        reason: 'the first catalog registry must be emitted',
      );
      expect(
        generated,
        contains('a2uiTwoBetaCatalogComponents'),
        reason: 'the second catalog registry must be emitted',
      );
      expect(
        generated,
        allOf(contains('TwoPanelComponent()'), contains('TwoCardComponent()')),
        reason: 'both codec-covered components are registered',
      );

      // --- The application itself, per owner (discriminating) --------------
      //
      // Level 2 is wired into EMISSION and SCHEMA, not only consistency
      // checking: `generateLibrary` resolves the catalogs before emitting,
      // stores the effective codec on `PropFieldEntry.resolvedCodec`, and
      // `CodeEmitter` / `SchemaAssembler` decode/assemble through it. The
      // decoder spelling below is therefore the direct observable of the
      // catalog-level codec reaching each owner's field.
      //
      // The cross-catalog CONSENSUS remains the second gate: the identity
      // `codec compactSizeCodec for TextSize` recorded by
      // `PropsGenerator._checkCatalogCodecConsistency` can only exist if the
      // catalog-level codec RESOLVED each owner's TextSize field, and group 2
      // (half_applied) pins the negative — when only one of two catalogs
      // declares the codec, the same check throws naming
      // `codec compactSizeCodec for TextSize` vs
      // `generated codec textSizeCodec for TextSize`.
      //
      // The second component is registered and generated, and the decoder
      // count below proves level 2 covered it too — not just the first
      // component (see group 2's per-owner error for the discriminating
      // failure mode).
      //
      // MUTATION-PROOF (verified by hand, keep as a review note): dropping
      // `codecs:` from the SECOND catalog of the fixture makes this test fail
      // at returnsNormally — the cross-catalog check throws
      // `The @A2uiGenProps class "TwoPanelProps" resolves type "TextSize"
      // differently in catalog "TwoAlphaCatalogDefinition" (codec
      // compactSizeCodec for TextSize) and catalog
      // "TwoBetaCatalogDefinition" (generated codec textSizeCodec for
      // TextSize)`. Dropping it from BOTH catalogs likewise fails group 2's
      // half_applied case, and it would also zero the compactSizeCodec decode
      // count below. The pins therefore cannot pass while the catalog codecs
      // are ignored.
      expect(
        generated,
        allOf(
          contains('final ComponentApi twoPanelComponentApi ='),
          contains('final ComponentApi twoCardComponentApi ='),
        ),
        reason:
            'BOTH codec-covered components must generate — the consensus '
            'applies to the second component, not only the first',
      );
      // The function args owner is covered too.
      expect(
        generated,
        contains('final FunctionApi twoGreetFunctionApi ='),
        reason: 'the codec-covered function args must generate',
      );
      // The catalog-level codec (D9 level 2) is the DECODE expression for
      // all three covered owners: TwoPanelProps.size, TwoCardProps.size, and
      // TwoGreetArgs.size.
      expect(
        RegExp('sizeDecoded = compactSizeCodec\\.decode\\(')
            .allMatches(generated)
            .length,
        3,
        reason:
            'the catalog-level compactSizeCodec must decode the TextSize '
            'field of every owner the catalogs register (TwoPanelProps, '
            'TwoCardProps, TwoGreetArgs) — exactly three applications',
      );
      // The D11 generated fallback decodes NOTHING while the catalog codec
      // covers the type.
      expect(
        RegExp('sizeDecoded = textSizeCodec\\.decode\\(')
            .allMatches(generated)
            .length,
        0,
        reason:
            'no owner may fall back to the generated textSizeCodec decode '
            'while the catalog codec resolves TextSize',
      );
      // The control: the uncodec'd PlainPanelProps DECODER carries neither
      // codec spelling — the generated constant declaration emitted once at
      // the top of the library (deduped) is not a decoder application, so the
      // count above counts real applications.
      final int plainStart = generated.indexOf(
        'final ComponentApi plainPanelComponentApi =',
      );
      final int plainEnd = generated.indexOf(
        'final ComponentApi twoCardComponentApi =',
      );
      expect(
        plainStart,
        greaterThan(-1),
        reason: 'the control component must emit',
      );
      expect(
        plainEnd,
        greaterThan(plainStart),
        reason: 'the second component must emit after the control',
      );
      final String plainChunk = generated.substring(plainStart, plainEnd);
      expect(
        plainChunk,
        isNot(contains('compactSizeCodec')),
        reason: 'the control component has no TextSize field and must not reference the codec',
      );
      expect(
        plainChunk,
        isNot(contains('sizeDecoded')),
        reason: 'the control component must not decode any TextSize field',
      );
    });
  });

  // =========================================================================
  // 2. Acceptance: the cross-catalog conflict fires through
  //    generateLibrary (shared seenByOwner), naming the type and both
  //    catalogs and both codec expressions.
  // =========================================================================

  group('cross-catalog codec conflict via generateLibrary (S2.5)', () {
    test('the same component resolving TextSize to two different catalog '
        'codecs fails naming the type and both catalogs', () {
      final InvalidGenerationSourceError error = expectBuildError(
        () => PropsGenerator().generateLibrary(conflictLibrary),
        expecting:
            'TextSize resolved by compactSizeCodec in one catalog and '
            'roomySizeCodec in the other',
      );
      expectMessage(error, <String>[
        'resolves type "TextSize" differently in catalog',
        'ConflictAlphaCatalogDefinition',
        'ConflictBetaCatalogDefinition',
        'codec compactSizeCodec for TextSize',
        'codec roomySizeCodec for TextSize',
      ]);
      expect(
        <String>[
          'ConflictAlphaCatalogDefinition',
          'ConflictBetaCatalogDefinition',
        ],
        contains(error.element?.name),
        reason: 'the error anchors on one of the two offending catalogs',
      );
    });

    test('a catalog codec in one catalog and the generated resolution in the '
        'other fails naming both identities', () {
      final InvalidGenerationSourceError error = expectBuildError(
        () => PropsGenerator().generateLibrary(halfLibrary),
        expecting:
            'TextSize resolved by the catalog codec in one catalog and the '
            'generated codec in the other',
      );
      expectMessage(error, <String>[
        'The @A2uiGenProps class "HalfPanelProps" resolves type "TextSize" '
            'differently in catalog',
        'HalfCodecsCatalogDefinition',
        'HalfPlainCatalogDefinition',
        'codec compactSizeCodec for TextSize',
        'generated codec textSizeCodec for TextSize',
      ]);
    });

    test('each catalog resolves on its own; the conflict lives at the library '
        'level, not in a single resolveCatalog', () {
      final InterfaceElement withCodecs = catalogDefinition(
        halfLibrary,
        'HalfCodecsCatalogDefinition',
      );
      final InterfaceElement plain = catalogDefinition(
        halfLibrary,
        'HalfPlainCatalogDefinition',
      );
      expect(
        () => PropsGenerator().resolveCatalog(withCodecs),
        returnsNormally,
        reason: 'the codec-declaring catalog is valid on its own',
      );
      expect(
        () => PropsGenerator().resolveCatalog(plain),
        returnsNormally,
        reason:
            'the codec-free catalog is valid on its own too: resolveCatalog '
            'starts a fresh seenByOwner, so the cross-catalog conflict can '
            'only fire through generateLibrary, which threads the shared map',
      );
    });
  });

  // =========================================================================
  // 3. The narrower levels (3 and 4) override the catalog codec end-to-end.
  // =========================================================================

  group('narrower levels override the catalog codec (S2.5, D9)', () {
    test('a props-level codec and a field codec override the catalog codec in '
        'both catalogs, so the library generates', () {
      late final String generated;
      expect(
        () => generated = PropsGenerator().generateLibrary(narrowLibrary),
        returnsNormally,
        reason:
            'NarrowPanelProps resolves TextSize to roomySizeCodec at the '
            'props level (3) in BOTH catalogs — the level-2 compactSizeCodec '
            'of the wide catalog must not shadow it — and NarrowGreetArgs '
            'resolves to compactSizeCodec at the field level (4) in both; '
            'without the override rule the wide and plain catalogs would '
            'disagree per owner',
      );

      // --- The override itself, observable in the output -------------------
      //
      // Levels 3 and 4 are both wired into EMISSION (the effective codec
      // rides `PropFieldEntry.resolvedCodec` into `CodeEmitter`), so each
      // owner's decoder spelling is the direct observable of the override:
      // the component field decodes through the PROPS-level (3) codec even
      // though the wide catalog declares compactSizeCodec at level 2, and
      // the args field decodes through the FIELD-level (4) codec.
      // The consensus remains the second gate: if level 3 did not override
      // level 2, the two catalogs would resolve NarrowPanelProps.TextSize to
      // `codec compactSizeCodec for TextSize` vs
      // `codec roomySizeCodec for TextSize` and generateLibrary would throw.

      // Level 3: the component decoder decodes `size` through the
      // PROPS-CLASS codec — exactly one application, and the level-2 catalog
      // codec appears nowhere in the component's decode route.
      expect(
        RegExp('sizeDecoded = roomySizeCodec\\.decode\\(')
            .allMatches(generated)
            .length,
        1,
        reason:
            'NarrowPanelProps.size must decode through the props-level (3) '
            'roomySizeCodec — the level-2 compactSizeCodec of the wide '
            'catalog must not shadow it',
      );
      // Level 4: the args decoder decodes `size` through the FIELD codec —
      // exactly one application.
      expect(
        RegExp('sizeDecoded = compactSizeCodec\\.decode\\(')
            .allMatches(generated)
            .length,
        1,
        reason:
            'only the field-level (4) application may decode through '
            'compactSizeCodec; the component field is owned by the '
            'props-level (3) roomySizeCodec',
      );
      // The generated fallback decodes NOTHING while levels 3 and 4 cover
      // the type.
      expect(
        RegExp('sizeDecoded = textSizeCodec\\.decode\\(')
            .allMatches(generated)
            .length,
        0,
        reason:
            'no field may fall back to the generated textSizeCodec decode '
            'while a narrower level covers TextSize',
      );
      expect(
        generated,
        contains('final ComponentApi narrowPanelComponentApi ='),
        reason: 'the props-level-overridden component must generate',
      );
      // MUTATION-PROOF (REASONED from the pinned implementation, not yet
      // executed as a fixture mutation — run before closing S2.5): deleting
      // the `codec: compactSizeCodec` argument from NarrowGreetArgs.size
      // makes the level-4 count pin fail (the args decoder falls back to the
      // generated constant, tripping the textSizeCodec count pin). Deleting
      // `codecs: [roomySizeCodec]` from NarrowPanelProps makes the level-3
      // count pin fail and the consensus throw. Both overrides are
      // load-bearing for this test, not decoration.
    });
  });
}
