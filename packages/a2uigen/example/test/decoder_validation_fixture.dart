/// Test-only fixture for the app-side decoder-validation tests
/// (`test/decoder_validation_test.dart`).
///
/// The app's `Table` declares no `minItems` / enum / required-scalar field, so
/// its generated decoder carries no `assert`. This file supplies the missing
/// executable half: three minimal `@A2uiGenProps` components, one per emitted
/// check, so the generated decoders in
/// `decoder_validation_fixture.a2ui.g.dart` carry the real asserts the
/// generator-side pins document but cannot execute.
///
/// The three fixtures:
/// * `Badge` — validating: `tags` (required `List<String>`, `minItems: 1`),
///   `tone` (the `BadgeTone` enum), `label` (required `String`).
/// * `QuietBadge` — same shape with `validate: false` on the component: every
///   field keeps only its `?? default` / zero-value fallback.
/// * `LoudBadge` — component validates but `tags` opts out at the field level
///   (`@A2uiGenProp(validate: false)`): `tags` falls back, `tone`/`label` assert.
///
/// Regenerate with `fvm flutter pub run build_runner build
/// --delete-conflicting-outputs`.
library;

import 'package:a2ui_core/a2ui_core.dart';
import 'package:a2ui_flutter/a2ui_flutter.dart';
import 'package:flutter/widgets.dart';
import 'package:json_schema_builder/json_schema_builder.dart';

import 'package:a2uigen_annotation/a2uigen_annotation.dart';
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

/// `tags` carries the `minItems` check, `tone` the enum check, `label` the
/// required-presence check.
@A2uiGenProps()
abstract class BadgeProps({
  @A2uiGenProp(description: 'Tags', minItems: 1)
  @override
  required final List<String> tags,
  @A2uiGenProp(description: 'Tone') @override final BadgeTone? tone,
  @A2uiGenProp(description: 'Label') @override required final String label,
}) with _$BadgeProps;

/// The `Badge` component: the generator reads static [BadgeComponent.build] and
/// emits [badgeComponentApi], the [badgePropsFrom] decoder, and the
/// `$BadgeComponent` base this class extends.
///
/// Zero-value renderings the fallback tests pin: `tags: []` → `Badge has no
/// tags.`, `label: ''` → `Badge: (none)`, `tone: null` → no tone Text.
@A2uiGenComponent('Badge', allowedChildren: [])
class BadgeComponent extends $BadgeComponent {
  BadgeComponent();

  static Widget build(
    BuildContext context,
    A2uiGenNode node,
    BadgeProps props,
  ) {
    return Column(
      children: <Widget>[
        if (props.tags.isEmpty)
          const Text('Badge has no tags.')
        else
          for (final String tag in props.tags) Text('tag: $tag'),
        if (props.tone case final BadgeTone tone) Text('tone: ${tone.wire}'),
        Text(props.label.isEmpty ? 'Badge: (none)' : 'Badge: ${props.label}'),
      ],
    );
  }
}

// The component-level opt-out: `validate: false` on the component annotation.

/// Same shape and constraints as [BadgeProps] (the flag never reaches the schema).
@A2uiGenProps()
abstract class QuietBadgeProps({
  @A2uiGenProp(description: 'Tags', minItems: 1)
  @override
  required final List<String> tags,
  @A2uiGenProp(description: 'Tone') @override final BadgeTone? tone,
  @A2uiGenProp(description: 'Label') @override required final String label,
}) with _$QuietBadgeProps;

/// Same rendering as [BadgeComponent]; the decoder carries no assert for any
/// field (the fallback carries every path).
@A2uiGenComponent('QuietBadge', allowedChildren: [], validate: false)
class QuietBadgeComponent extends $QuietBadgeComponent {
  QuietBadgeComponent();

  static Widget build(
    BuildContext context,
    A2uiGenNode node,
    QuietBadgeProps props,
  ) {
    return Column(
      children: <Widget>[
        if (props.tags.isEmpty)
          const Text('Badge has no tags.')
        else
          for (final String tag in props.tags) Text('tag: $tag'),
        if (props.tone case final BadgeTone tone) Text('tone: ${tone.wire}'),
        Text(props.label.isEmpty ? 'Badge: (none)' : 'Badge: ${props.label}'),
      ],
    );
  }
}

// The field-level opt-out: the component validates, one field does not.

/// Identical to [BadgeProps] except `tags` opts out at the field level; field
/// wins over component, the other fields keep their checks.
@A2uiGenProps()
abstract class LoudBadgeProps({
  @A2uiGenProp(description: 'Tags', minItems: 1, validate: false)
  @override
  required final List<String> tags,
  @A2uiGenProp(description: 'Tone') @override final BadgeTone? tone,
  @A2uiGenProp(description: 'Label') @override required final String label,
}) with _$LoudBadgeProps;

/// Same rendering as [BadgeComponent]; only the `tags` decoder check is missing.
@A2uiGenComponent('LoudBadge', allowedChildren: [])
class LoudBadgeComponent extends $LoudBadgeComponent {
  LoudBadgeComponent();

  static Widget build(
    BuildContext context,
    A2uiGenNode node,
    LoudBadgeProps props,
  ) {
    return Column(
      children: <Widget>[
        if (props.tags.isEmpty)
          const Text('Badge has no tags.')
        else
          for (final String tag in props.tags) Text('tag: $tag'),
        if (props.tone case final BadgeTone tone) Text('tone: ${tone.wire}'),
        Text(props.label.isEmpty ? 'Badge: (none)' : 'Badge: ${props.label}'),
      ],
    );
  }
}
