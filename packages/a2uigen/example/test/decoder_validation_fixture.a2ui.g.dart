// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format width=80

part of 'decoder_validation_fixture.dart';

// **************************************************************************
// A2uiGenPropsGenerator
// **************************************************************************

const A2uiCodec<BadgeTone> badgeToneCodec = _BadgeToneCodec();

final class _BadgeToneCodec extends A2uiCodec<BadgeTone> {
  const _BadgeToneCodec();

  @override
  Map<String, Object?> get schema => <String, Object?>{
    'type': 'string',
    'enum': <Object?>['info', 'warn'],
    'description': 'Tone',
  };

  @override
  BadgeTone? decode(Object? raw, A2uiCodecContext ctx) =>
      BadgeTone.fromJson(A2uiCodecContext.asString(raw));

  @override
  Object? encode(BadgeTone value, A2uiCodecContext ctx) => value.toJson();
}

/// The generated contract of [BadgeProps]: one abstract getter per property,
/// `copyWith`, and
/// field-wise `==` / `hashCode` — `List` fields compare by identity,
/// matching freezed's documented behaviour.
mixin _$BadgeProps {
  List<String> get tags;
  BadgeTone? get tone;
  String get label;

  BadgeProps copyWith({List<String>? tags, BadgeTone? tone, String? label}) =>
      _BadgeProps(
        tags: tags ?? this.tags,
        tone: tone ?? this.tone,
        label: label ?? this.label,
      );

  @override
  bool operator ==(Object other) =>
      other is _BadgeProps &&
      other.tags == tags &&
      other.tone == tone &&
      other.label == label;

  @override
  int get hashCode => Object.hash(tags, tone, label);

  @override
  String toString() => 'BadgeProps(tags: $tags, tone: $tone, label: $label)';
}

/// The generated concrete implementation of [BadgeProps] — the storage the
/// user class leaves to the part file (freezed's Concrete half).
class _BadgeProps implements BadgeProps {
  const _BadgeProps({required this.tags, this.tone, required this.label});

  @override
  final List<String> tags;

  @override
  final BadgeTone? tone;

  @override
  final String label;

  @override
  BadgeProps copyWith({List<String>? tags, BadgeTone? tone, String? label}) =>
      _BadgeProps(
        tags: tags ?? this.tags,
        tone: tone ?? this.tone,
        label: label ?? this.label,
      );
}

const Map<String, Object?> _badgeSchema = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'component': <String, Object?>{'const': 'Badge'},
    'tags': <String, Object?>{
      'oneOf': <Object?>[
        <String, Object?>{
          'type': 'array',
          'items': <String, Object?>{'type': 'string'},
        },
        <String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            '@path': <String, Object?>{'type': 'string'},
          },
          'required': <Object?>['@path'],
          'commonTypesRef': 'common_types.json#/\$defs/DataBinding',
        },
        <String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            '@call': <String, Object?>{'type': 'string'},
          },
          'required': <Object?>['@call'],
          'commonTypesRef': 'common_types.json#/\$defs/FunctionCall',
        },
      ],
      'commonTypesRef': 'common_types.json#/\$defs/DynamicStringList',
      'minItems': 1,
      'description': 'Tags',
    },
    'tone': <String, Object?>{
      'type': 'string',
      'enum': <Object?>['info', 'warn'],
      'description': 'Tone',
    },
    'label': <String, Object?>{
      'oneOf': <Object?>[
        <String, Object?>{'type': 'string'},
        <String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            '@path': <String, Object?>{'type': 'string'},
          },
          'required': <Object?>['@path'],
          'commonTypesRef': 'common_types.json#/\$defs/DataBinding',
        },
        <String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            '@call': <String, Object?>{'type': 'string'},
          },
          'required': <Object?>['@call'],
          'commonTypesRef': 'common_types.json#/\$defs/FunctionCall',
        },
      ],
      'commonTypesRef': 'common_types.json#/\$defs/DynamicString',
      'description': 'Label',
    },
    'weight': <String, Object?>{
      'type': 'number',
      'description': 'The relative weight of this component within a Row or Column. This is similar to the CSS \'flex-grow\' property. Note: this may ONLY be set when the component is a direct descendant of a Row or Column.',
      'catalogDefRef': '#/\$defs/Weight',
    },
  },
  'required': <Object?>['component', 'tags', 'label'],
};

final ComponentApi badgeComponentApi = ComponentApi(
  name: 'Badge',
  schema: Schema.fromMap(_badgeSchema),
  allowedChildren: <String>[],
);

BadgeProps badgePropsFrom(
  ComponentProps raw,
  ComponentNode<ComponentImplementation> node,
) {
  final List<String>? tagsDecoded = stringList.decode(
    A2uiCodec.unwrapDeep(raw['tags']),
    A2uiComponentCodecContext(key: 'tags', props: raw),
  );
  final BadgeTone? toneDecoded = badgeToneCodec.decode(
    A2uiCodec.unwrapDeep(raw['tone']),
    A2uiComponentCodecContext(key: 'tone', props: raw),
  );
  final String toneWire =
      A2uiCodecContext.asString(A2uiCodec.unwrapDeep(raw['tone'])) ?? 'null';
  final String? labelDecoded = string.decode(
    A2uiCodec.unwrapDeep(raw['label']),
    A2uiComponentCodecContext(key: 'label', props: raw),
  );
  assert(
    (tagsDecoded ?? const []).length >= 1,
    'Badge.tags: expected at least 1 item',
  );
  if (toneWire != 'null') {
    if (toneDecoded == null) {
      throw FormatException(
        'Badge.tone: ' + toneWire + ' is not a BadgeTone value',
      );
    }
  }
  return _BadgeProps(
    tags: tagsDecoded ?? <String>[],
    tone: toneDecoded,
    label: labelDecoded ?? '',
  );
}

class $BadgeComponent extends ComponentImplementation {
  static const ComponentSpec spec = ComponentSpec(
    'Badge',
    _badgeSchema,
    allowedChildren: <String>[],
  );

  $BadgeComponent()
    : super(
        name: badgeComponentApi.name,
        schema: badgeComponentApi.schema,
        allowedChildren: <String>[],
        builder:
            (
              BuildContext context,
              ComponentNode<ComponentImplementation> node,
              ComponentProps raw,
              Object? _,
            ) => BadgeComponent.build(
              context,
              A2uiGenNode(node),
              badgePropsFrom(raw, node),
            ),
      );
}

/// The generated contract of [QuietBadgeProps]: one abstract getter per property,
/// `copyWith`, and
/// field-wise `==` / `hashCode` — `List` fields compare by identity,
/// matching freezed's documented behaviour.
mixin _$QuietBadgeProps {
  List<String> get tags;
  BadgeTone? get tone;
  String get label;

  QuietBadgeProps copyWith({
    List<String>? tags,
    BadgeTone? tone,
    String? label,
  }) => _QuietBadgeProps(
    tags: tags ?? this.tags,
    tone: tone ?? this.tone,
    label: label ?? this.label,
  );

  @override
  bool operator ==(Object other) =>
      other is _QuietBadgeProps &&
      other.tags == tags &&
      other.tone == tone &&
      other.label == label;

  @override
  int get hashCode => Object.hash(tags, tone, label);

  @override
  String toString() =>
      'QuietBadgeProps(tags: $tags, tone: $tone, label: $label)';
}

/// The generated concrete implementation of [QuietBadgeProps] — the storage the
/// user class leaves to the part file (freezed's Concrete half).
class _QuietBadgeProps implements QuietBadgeProps {
  const _QuietBadgeProps({required this.tags, this.tone, required this.label});

  @override
  final List<String> tags;

  @override
  final BadgeTone? tone;

  @override
  final String label;

  @override
  QuietBadgeProps copyWith({
    List<String>? tags,
    BadgeTone? tone,
    String? label,
  }) => _QuietBadgeProps(
    tags: tags ?? this.tags,
    tone: tone ?? this.tone,
    label: label ?? this.label,
  );
}

const Map<String, Object?> _quietBadgeSchema = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'component': <String, Object?>{'const': 'QuietBadge'},
    'tags': <String, Object?>{
      'oneOf': <Object?>[
        <String, Object?>{
          'type': 'array',
          'items': <String, Object?>{'type': 'string'},
        },
        <String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            '@path': <String, Object?>{'type': 'string'},
          },
          'required': <Object?>['@path'],
          'commonTypesRef': 'common_types.json#/\$defs/DataBinding',
        },
        <String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            '@call': <String, Object?>{'type': 'string'},
          },
          'required': <Object?>['@call'],
          'commonTypesRef': 'common_types.json#/\$defs/FunctionCall',
        },
      ],
      'commonTypesRef': 'common_types.json#/\$defs/DynamicStringList',
      'minItems': 1,
      'description': 'Tags',
    },
    'tone': <String, Object?>{
      'type': 'string',
      'enum': <Object?>['info', 'warn'],
      'description': 'Tone',
    },
    'label': <String, Object?>{
      'oneOf': <Object?>[
        <String, Object?>{'type': 'string'},
        <String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            '@path': <String, Object?>{'type': 'string'},
          },
          'required': <Object?>['@path'],
          'commonTypesRef': 'common_types.json#/\$defs/DataBinding',
        },
        <String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            '@call': <String, Object?>{'type': 'string'},
          },
          'required': <Object?>['@call'],
          'commonTypesRef': 'common_types.json#/\$defs/FunctionCall',
        },
      ],
      'commonTypesRef': 'common_types.json#/\$defs/DynamicString',
      'description': 'Label',
    },
    'weight': <String, Object?>{
      'type': 'number',
      'description': 'The relative weight of this component within a Row or Column. This is similar to the CSS \'flex-grow\' property. Note: this may ONLY be set when the component is a direct descendant of a Row or Column.',
      'catalogDefRef': '#/\$defs/Weight',
    },
  },
  'required': <Object?>['component', 'tags', 'label'],
};

final ComponentApi quietBadgeComponentApi = ComponentApi(
  name: 'QuietBadge',
  schema: Schema.fromMap(_quietBadgeSchema),
  allowedChildren: <String>[],
);

QuietBadgeProps quietBadgePropsFrom(
  ComponentProps raw,
  ComponentNode<ComponentImplementation> node,
) {
  final List<String>? tagsDecoded = stringList.decode(
    A2uiCodec.unwrapDeep(raw['tags']),
    A2uiComponentCodecContext(key: 'tags', props: raw),
  );
  final BadgeTone? toneDecoded = badgeToneCodec.decode(
    A2uiCodec.unwrapDeep(raw['tone']),
    A2uiComponentCodecContext(key: 'tone', props: raw),
  );
  final String? labelDecoded = string.decode(
    A2uiCodec.unwrapDeep(raw['label']),
    A2uiComponentCodecContext(key: 'label', props: raw),
  );
  return _QuietBadgeProps(
    tags: tagsDecoded ?? <String>[],
    tone: toneDecoded,
    label: labelDecoded ?? '',
  );
}

class $QuietBadgeComponent extends ComponentImplementation {
  static const ComponentSpec spec = ComponentSpec(
    'QuietBadge',
    _quietBadgeSchema,
    allowedChildren: <String>[],
  );

  $QuietBadgeComponent()
    : super(
        name: quietBadgeComponentApi.name,
        schema: quietBadgeComponentApi.schema,
        allowedChildren: <String>[],
        builder:
            (
              BuildContext context,
              ComponentNode<ComponentImplementation> node,
              ComponentProps raw,
              Object? _,
            ) => QuietBadgeComponent.build(
              context,
              A2uiGenNode(node),
              quietBadgePropsFrom(raw, node),
            ),
      );
}

/// The generated contract of [LoudBadgeProps]: one abstract getter per property,
/// `copyWith`, and
/// field-wise `==` / `hashCode` — `List` fields compare by identity,
/// matching freezed's documented behaviour.
mixin _$LoudBadgeProps {
  List<String> get tags;
  BadgeTone? get tone;
  String get label;

  LoudBadgeProps copyWith({
    List<String>? tags,
    BadgeTone? tone,
    String? label,
  }) => _LoudBadgeProps(
    tags: tags ?? this.tags,
    tone: tone ?? this.tone,
    label: label ?? this.label,
  );

  @override
  bool operator ==(Object other) =>
      other is _LoudBadgeProps &&
      other.tags == tags &&
      other.tone == tone &&
      other.label == label;

  @override
  int get hashCode => Object.hash(tags, tone, label);

  @override
  String toString() =>
      'LoudBadgeProps(tags: $tags, tone: $tone, label: $label)';
}

/// The generated concrete implementation of [LoudBadgeProps] — the storage the
/// user class leaves to the part file (freezed's Concrete half).
class _LoudBadgeProps implements LoudBadgeProps {
  const _LoudBadgeProps({required this.tags, this.tone, required this.label});

  @override
  final List<String> tags;

  @override
  final BadgeTone? tone;

  @override
  final String label;

  @override
  LoudBadgeProps copyWith({
    List<String>? tags,
    BadgeTone? tone,
    String? label,
  }) => _LoudBadgeProps(
    tags: tags ?? this.tags,
    tone: tone ?? this.tone,
    label: label ?? this.label,
  );
}

const Map<String, Object?> _loudBadgeSchema = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'component': <String, Object?>{'const': 'LoudBadge'},
    'tags': <String, Object?>{
      'oneOf': <Object?>[
        <String, Object?>{
          'type': 'array',
          'items': <String, Object?>{'type': 'string'},
        },
        <String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            '@path': <String, Object?>{'type': 'string'},
          },
          'required': <Object?>['@path'],
          'commonTypesRef': 'common_types.json#/\$defs/DataBinding',
        },
        <String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            '@call': <String, Object?>{'type': 'string'},
          },
          'required': <Object?>['@call'],
          'commonTypesRef': 'common_types.json#/\$defs/FunctionCall',
        },
      ],
      'commonTypesRef': 'common_types.json#/\$defs/DynamicStringList',
      'minItems': 1,
      'description': 'Tags',
    },
    'tone': <String, Object?>{
      'type': 'string',
      'enum': <Object?>['info', 'warn'],
      'description': 'Tone',
    },
    'label': <String, Object?>{
      'oneOf': <Object?>[
        <String, Object?>{'type': 'string'},
        <String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            '@path': <String, Object?>{'type': 'string'},
          },
          'required': <Object?>['@path'],
          'commonTypesRef': 'common_types.json#/\$defs/DataBinding',
        },
        <String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            '@call': <String, Object?>{'type': 'string'},
          },
          'required': <Object?>['@call'],
          'commonTypesRef': 'common_types.json#/\$defs/FunctionCall',
        },
      ],
      'commonTypesRef': 'common_types.json#/\$defs/DynamicString',
      'description': 'Label',
    },
    'weight': <String, Object?>{
      'type': 'number',
      'description': 'The relative weight of this component within a Row or Column. This is similar to the CSS \'flex-grow\' property. Note: this may ONLY be set when the component is a direct descendant of a Row or Column.',
      'catalogDefRef': '#/\$defs/Weight',
    },
  },
  'required': <Object?>['component', 'tags', 'label'],
};

final ComponentApi loudBadgeComponentApi = ComponentApi(
  name: 'LoudBadge',
  schema: Schema.fromMap(_loudBadgeSchema),
  allowedChildren: <String>[],
);

LoudBadgeProps loudBadgePropsFrom(
  ComponentProps raw,
  ComponentNode<ComponentImplementation> node,
) {
  final List<String>? tagsDecoded = stringList.decode(
    A2uiCodec.unwrapDeep(raw['tags']),
    A2uiComponentCodecContext(key: 'tags', props: raw),
  );
  final BadgeTone? toneDecoded = badgeToneCodec.decode(
    A2uiCodec.unwrapDeep(raw['tone']),
    A2uiComponentCodecContext(key: 'tone', props: raw),
  );
  final String toneWire =
      A2uiCodecContext.asString(A2uiCodec.unwrapDeep(raw['tone'])) ?? 'null';
  final String? labelDecoded = string.decode(
    A2uiCodec.unwrapDeep(raw['label']),
    A2uiComponentCodecContext(key: 'label', props: raw),
  );
  if (toneWire != 'null') {
    if (toneDecoded == null) {
      throw FormatException(
        'LoudBadge.tone: ' + toneWire + ' is not a BadgeTone value',
      );
    }
  }
  return _LoudBadgeProps(
    tags: tagsDecoded ?? <String>[],
    tone: toneDecoded,
    label: labelDecoded ?? '',
  );
}

class $LoudBadgeComponent extends ComponentImplementation {
  static const ComponentSpec spec = ComponentSpec(
    'LoudBadge',
    _loudBadgeSchema,
    allowedChildren: <String>[],
  );

  $LoudBadgeComponent()
    : super(
        name: loudBadgeComponentApi.name,
        schema: loudBadgeComponentApi.schema,
        allowedChildren: <String>[],
        builder:
            (
              BuildContext context,
              ComponentNode<ComponentImplementation> node,
              ComponentProps raw,
              Object? _,
            ) => LoudBadgeComponent.build(
              context,
              A2uiGenNode(node),
              loudBadgePropsFrom(raw, node),
            ),
      );
}
