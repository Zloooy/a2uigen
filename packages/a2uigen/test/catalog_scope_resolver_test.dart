library;

import 'dart:io' as io;

import 'package:a2uigen/src/props_generator.dart' show PropsGenerator;
import 'package:analyzer/dart/element/element.dart';
import 'package:test/test.dart';
import 'package:source_gen/source_gen.dart' show InvalidGenerationSourceError;

import 'support/analyzer_harness.dart';

const String _kSharedSource = r'''
import 'package:a2uigen_annotation/a2uigen_annotation.dart';

class BuildContext {}

class A2uiGenNode {}

class Widget {}

/// The plain-named context type the `@A2uiGenFunction` class's `call` method's
/// named parameter — recognized by *declared name*.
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

@A2uiGenComponent('TwoPanel', allowedChildren: [])
class TwoPanelComponent extends $TwoPanelComponent {
  const TwoPanelComponent();

  static const ComponentSpec spec = ComponentSpec(
    'TwoPanel',
    <String, Object?>{'type': 'object'},
    allowedChildren: <String>[],
  );

  static Widget build({
    /// Heading
    required String? title,
    /// Text size
    TextSize? size,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

/// A props class with NO codec-requiring field — the control for the negative
/// assertions below: its chunk legitimately carries neither codec spelling.
abstract class $PlainPanelComponent extends ComponentImplementation {}

@A2uiGenComponent('PlainPanel', allowedChildren: [])
class PlainPanelComponent extends $PlainPanelComponent {
  const PlainPanelComponent();

  static const ComponentSpec spec = ComponentSpec(
    'PlainPanel',
    <String, Object?>{'type': 'object'},
    allowedChildren: <String>[],
  );

  static Widget build({
    /// Heading
    required String? title,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

/// The SECOND codec-covered component: its `size` field sits after the first
/// component's (and after the uncodec'd control's) in declaration order, so
/// the per-owner assertions below prove level 2 reached the SECOND component,
/// not just the first.
abstract class $TwoCardComponent extends ComponentImplementation {}

@A2uiGenComponent('TwoCard', allowedChildren: [])
class TwoCardComponent extends $TwoCardComponent {
  const TwoCardComponent();

  static const ComponentSpec spec = ComponentSpec(
    'TwoCard',
    <String, Object?>{'type': 'object'},
    allowedChildren: <String>[],
  );

  static Widget build({
    /// Text size
    TextSize? size,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

abstract class $TwoGreetFunction extends FunctionImplementation {}

@A2uiGenFunction('twoGreet', returnType: A2uiFunctionReturn.string())
class TwoGreetFunction extends $TwoGreetFunction {
  const TwoGreetFunction();

  static const FunctionSpec spec = FunctionSpec(
    'twoGreet',
    <String, Object?>{'type': 'object'},
    returnType: A2uiFunctionReturn.string(),
  );

  static String call({
    /// Text size
    TextSize? size,
    DataContext? dataContext,
  }) => throw UnimplementedError();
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

@A2uiGenComponent('ConfPanel', allowedChildren: [])
class ConfPanelComponent extends $ConfPanelComponent {
  const ConfPanelComponent();

  static const ComponentSpec spec = ComponentSpec(
    'ConfPanel',
    <String, Object?>{'type': 'object'},
    allowedChildren: <String>[],
  );

  static Widget build({
    /// Text size
    TextSize? size,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

abstract class $ConfCardComponent extends ComponentImplementation {}

@A2uiGenComponent('ConfCard', allowedChildren: [])
class ConfCardComponent extends $ConfCardComponent {
  const ConfCardComponent();

  static const ComponentSpec spec = ComponentSpec(
    'ConfCard',
    <String, Object?>{'type': 'object'},
    allowedChildren: <String>[],
  );

  static Widget build({
    /// Text size
    TextSize? size,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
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

@A2uiGenComponent('HalfPanel', allowedChildren: [])
class HalfPanelComponent extends $HalfPanelComponent {
  const HalfPanelComponent();

  static const ComponentSpec spec = ComponentSpec(
    'HalfPanel',
    <String, Object?>{'type': 'object'},
    allowedChildren: <String>[],
  );

  static Widget build({
    /// Text size
    TextSize? size,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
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

@A2uiGenComponent('NarrowPanel', allowedChildren: [],
    codecs: <A2uiCodec<Object?>>[roomySizeCodec])
class NarrowPanelComponent extends $NarrowPanelComponent {
  const NarrowPanelComponent();

  static const ComponentSpec spec = ComponentSpec(
    'NarrowPanel',
    <String, Object?>{'type': 'object'},
    allowedChildren: <String>[],
  );

  static Widget build({
    /// Text size
    TextSize? size,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

abstract class $NarrowGreetFunction extends FunctionImplementation {}

@A2uiGenFunction('narrowGreet', returnType: A2uiFunctionReturn.string())
class NarrowGreetFunction extends $NarrowGreetFunction {
  const NarrowGreetFunction();

  static const FunctionSpec spec = FunctionSpec(
    'narrowGreet',
    <String, Object?>{'type': 'object'},
    returnType: A2uiFunctionReturn.string(),
  );

  static String call({
    /// Text size
    @A2uiGenProp(codec: compactSizeCodec) TextSize? size,
    DataContext? dataContext,
  }) => throw UnimplementedError();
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

void expectMessage(InvalidGenerationSourceError error, List<String> fragments) {
  for (final String fragment in fragments) {
    expect(
      error.message,
      contains(fragment),
      reason: 'the message must contain "$fragment": ${error.message}',
    );
  }
}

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

      expect(
        generated,
        contains('final FunctionApi twoGreetFunctionApi ='),
        reason: 'the codec-covered function args must generate',
      );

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

      expect(
        RegExp('sizeDecoded = textSizeCodec\\.decode\\(')
            .allMatches(generated)
            .length,
        0,
        reason:
            'no owner may fall back to the generated textSizeCodec decode '
            'while the catalog codec resolves TextSize',
      );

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
        'The @A2uiGenProps class "HalfPanelComponent" resolves type "TextSize" '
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
    });
  });
}
