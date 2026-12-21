/// Test-only fixture for the app-side decoder-validation tests
/// (`test/decoder_validation_test.dart`).
///
/// The app's `Table` declares no `minItems` / enum / required-scalar field, so
/// its generated decoder carries no `assert`. This file supplies the missing
/// executable half: three minimal components, one per emitted check, so the
/// generated decoders in `decoder_validation_fixture.a2ui.g.dart` carry the
/// real asserts the generator-side pins document but cannot execute.
///
/// The three fixtures (new directParams API — named parameters on the component
/// class, no top-level Props/Args classes):
/// * `Badge` — validating: `tags` (required `List<String>`, `minItems: 1`),
///   `tone` (the `BadgeTone` enum), `label` (required `String`).
/// * `QuietBadge` — same shape with `validate: false` on the component: every
///   field keeps only its `?? default` / zero-value fallback.
/// * `LoudBadge` — component validates but `tags` opts out at the field level
///   (`@A2uiGenProp(validate: false)`): `tags` falls back, `tone`/`label` assert.
///
/// Regenerate with `dart run build_runner build
/// --delete-conflicting-outputs`.
library;

import 'package:a2ui_core/a2ui_core.dart';
import 'package:a2ui_flutter/a2ui_flutter.dart';
import 'package:flutter/widgets.dart';
import 'package:json_schema_builder/json_schema_builder.dart';

import 'package:a2uigen_annotation/a2uigen_annotation.dart';
import 'package:example/src/a2ui_node.dart';
part 'decoder_validation_fixture.a2ui.g.dart';

// The hand-written enum class (the reader's four-part structural contract).

/// The `Badge` tone vocabulary: `info` then `warn`, so fallbacks are distinct.
enum BadgeTone {
  info('info'),
  warn('warn');

  const BadgeTone(this.wire);

  /// The wire spelling this member encodes to and decodes from.
  final String wire;

  String toJson() => wire;

  static BadgeTone? fromJson(String? value) => switch (value) {
    'info' => BadgeTone.info,
    'warn' => BadgeTone.warn,
    _ => null,
  };
}

// The validating Badge: one field per emitted check.

/// The `Badge` component: the generator reads static [BadgeComponent.build] and
/// emits [badgeComponentApi], the inline decoder, and the `$BadgeComponent`
/// base this class extends.
///
/// Zero-value renderings the fallback tests pin: `tags: []` → `Badge has no
/// tags.`, `label: ''` → `Badge: (none)`, `tone: null` → no tone Text.
@A2uiGenComponent('Badge', allowedChildren: [])
class BadgeComponent extends $BadgeComponent {
  BadgeComponent();

  /// The catalog entry carrier this class takes from `$BadgeComponent`
  /// (`static const ComponentSpec spec`), re-declared so the
  /// `@A2uiGenCatalog(components: [BadgeComponent.spec])` entry names this class.
  static const ComponentSpec spec = $BadgeComponent.spec;

  static Widget build({
    /// Tags
    @A2uiGenProp(codec: A2uiConstrainedCodec(stringList, {'minItems': 1}))
    required List<String> tags,

    /// Tone
    BadgeTone? tone,

    /// Label
    required String label,

    required BuildContext context,
    A2uiGenNode? node,
  }) {
    return Column(
      children: <Widget>[
        if (tags.isEmpty)
          const Text('Badge has no tags.')
        else
          for (final String tag in tags) Text('tag: $tag'),
        if (tone case final BadgeTone t) Text('tone: ${t.wire}'),
        Text(label.isEmpty ? 'Badge: (none)' : 'Badge: $label'),
      ],
    );
  }
}

// The component-level opt-out: `validate: false` on the component annotation.

/// Same rendering as [BadgeComponent]; the decoder carries no assert for any
/// field (the fallback carries every path).
@A2uiGenComponent('QuietBadge', allowedChildren: [], validate: false)
class QuietBadgeComponent extends $QuietBadgeComponent {
  QuietBadgeComponent();

  /// The catalog entry carrier this class takes from `$QuietBadgeComponent`
  /// (`static const ComponentSpec spec`), re-declared so the
  /// `@A2uiGenCatalog(components: [QuietBadgeComponent.spec])` entry names this
  /// class.
  static const ComponentSpec spec = $QuietBadgeComponent.spec;

  static Widget build({
    /// Tags
    @A2uiGenProp(codec: A2uiConstrainedCodec(stringList, {'minItems': 1}))
    required List<String> tags,

    /// Tone
    BadgeTone? tone,

    /// Label
    required String label,

    required BuildContext context,
    A2uiGenNode? node,
  }) {
    return Column(
      children: <Widget>[
        if (tags.isEmpty)
          const Text('Badge has no tags.')
        else
          for (final String tag in tags) Text('tag: $tag'),
        if (tone case final BadgeTone t) Text('tone: ${t.wire}'),
        Text(label.isEmpty ? 'Badge: (none)' : 'Badge: $label'),
      ],
    );
  }
}

// The field-level opt-out: the component validates, one field does not.

/// Same rendering as [BadgeComponent]; only the `tags` decoder check is missing.
@A2uiGenComponent('LoudBadge', allowedChildren: [])
class LoudBadgeComponent extends $LoudBadgeComponent {
  LoudBadgeComponent();

  /// The catalog entry carrier this class takes from `$LoudBadgeComponent`
  /// (`static const ComponentSpec spec`), re-declared so the
  /// `@A2uiGenCatalog(components: [LoudBadgeComponent.spec])` entry names this
  /// class.
  static const ComponentSpec spec = $LoudBadgeComponent.spec;

  static Widget build({
    /// Tags
    @A2uiGenProp(
      codec: A2uiConstrainedCodec(stringList, {'minItems': 1}),
      validate: false,
    )
    required List<String> tags,

    /// Tone
    BadgeTone? tone,

    /// Label
    required String label,

    required BuildContext context,
    A2uiGenNode? node,
  }) {
    return Column(
      children: <Widget>[
        if (tags.isEmpty)
          const Text('Badge has no tags.')
        else
          for (final String tag in tags) Text('tag: $tag'),
        if (tone case final BadgeTone t) Text('tone: ${t.wire}'),
        Text(label.isEmpty ? 'Badge: (none)' : 'Badge: $label'),
      ],
    );
  }
}
