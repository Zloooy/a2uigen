// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format width=80

part of 'decoder_validation_fixture.dart';

// **************************************************************************
// A2uiGenPropsGenerator
// **************************************************************************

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

final ComponentApi badgeComponentApi = ComponentApi(
  name: 'Badge',
  schema: Schema.fromMap(<String, Object?>{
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
  }),
  allowedChildren: <String>[],
);

BadgeProps badgePropsFrom(ComponentProps raw) {
  final List<String> tags = raw.list('tags').whereType<String>().toList();
  final String toneWire = raw.string('tone') ?? 'null';
  final BadgeTone? tone = BadgeTone.fromJson(raw.string('tone'));
  assert(tags.length >= 1, 'Badge.tags: expected at least 1 item');
  if (toneWire != 'null') {
    if (tone == null) {
      throw FormatException(
        'Badge.tone: ' + toneWire + ' is not a BadgeTone value',
      );
    }
  }
  return _BadgeProps(
    tags: raw.list('tags').whereType<String>().toList(),
    tone: BadgeTone.fromJson(raw.string('tone')),
    label: raw.string('label') ?? '',
  );
}

class $BadgeComponent extends ComponentImplementation {
  static const ComponentSpec spec = ComponentSpec('Badge', <String, Object?>{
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
  }, allowedChildren: <String>[]);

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
              badgePropsFrom(raw),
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

final ComponentApi quietBadgeComponentApi = ComponentApi(
  name: 'QuietBadge',
  schema: Schema.fromMap(<String, Object?>{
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
  }),
  allowedChildren: <String>[],
);

QuietBadgeProps quietBadgePropsFrom(ComponentProps raw) {
  return _QuietBadgeProps(
    tags: raw.list('tags').whereType<String>().toList(),
    tone: BadgeTone.fromJson(raw.string('tone')),
    label: raw.string('label') ?? '',
  );
}

class $QuietBadgeComponent extends ComponentImplementation {
  static const ComponentSpec spec = ComponentSpec(
    'QuietBadge',
    <String, Object?>{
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
    },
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
              quietBadgePropsFrom(raw),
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

final ComponentApi loudBadgeComponentApi = ComponentApi(
  name: 'LoudBadge',
  schema: Schema.fromMap(<String, Object?>{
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
  }),
  allowedChildren: <String>[],
);

LoudBadgeProps loudBadgePropsFrom(ComponentProps raw) {
  final String toneWire = raw.string('tone') ?? 'null';
  final BadgeTone? tone = BadgeTone.fromJson(raw.string('tone'));
  if (toneWire != 'null') {
    if (tone == null) {
      throw FormatException(
        'LoudBadge.tone: ' + toneWire + ' is not a BadgeTone value',
      );
    }
  }
  return _LoudBadgeProps(
    tags: raw.list('tags').whereType<String>().toList(),
    tone: BadgeTone.fromJson(raw.string('tone')),
    label: raw.string('label') ?? '',
  );
}

class $LoudBadgeComponent extends ComponentImplementation {
  static const ComponentSpec spec = ComponentSpec(
    'LoudBadge',
    <String, Object?>{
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
    },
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
              loudBadgePropsFrom(raw),
            ),
      );
}
