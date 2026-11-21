/// Evaluates a `Schema` expression to the plain `Map<String, Object?>` the
/// classifier reads. Sources are read from the declaration AST through
/// [ElementReader], interpreting the known `Schema.*` factory calls and bare
/// map/list literals. `CommonSchemasV1`/`CommonSchemas` members resolve through
/// the element model of `a2ui_core`; [commonSchemaFallback] is the last resort.
library;

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:collection/collection.dart';

import 'element_reader.dart';
import 'sdk_contract.dart' show componentApiName;

// ignore_for_file: experimental_member_use

/// The `commonTypesRef` marker key `_withRef` adds to a common-type schema.
const String kCommonTypesRef = 'commonTypesRef';

/// The `commonTypesRef` marker map for the common type [name], as
/// `a2ui_core`'s `_withRef` writes it.
Map<String, Object?> commonTypesRef(String name) => <String, Object?>{
  kCommonTypesRef: 'common_types.json#/\$defs/$name',
};

/// Evaluates `Schema` expressions from a given referencing library.
class SchemaEvaluator {
  /// Creates an evaluator that resolves `final` initializers visible from
  /// [fromLibrary].
  SchemaEvaluator(this._reader, this._fromLibrary);

  final ElementReader _reader;
  final LibraryElement _fromLibrary;

  /// Evaluates the schema expression [expression] (e.g. the `schema:` argument
  /// of a `ComponentApi(...)` literal), or `null` when it is not one of the
  /// supported shapes.
  Map<String, Object?>? tryEvaluate(Expression expression) =>
      _evalSchemaExpression(expression);

  Map<String, Object?>? _evalSchemaExpression(Expression expression) {
    // A schema expression can chain through `final` initializers; track the
    // declarations on the stack so a cyclic initializer cannot loop forever.
    final Object? key = _resolveKey(expression);
    if (key == null) return _evalSchemaShape(expression);
    if (!_resolving.add(key)) return null;
    try {
      return _evalSchemaShape(expression);
    } finally {
      _resolving.remove(key);
    }
  }

  final Set<Object> _resolving = <Object>{};

  /// The cycle-detection key for [expression]: the element of a reference to a
  /// named declaration, or `null` when [expression] is not such a reference.
  Object? _resolveKey(Expression expression) => switch (expression) {
    final SimpleIdentifier simple => simple.element,
    final PrefixedIdentifier prefixed => prefixed.identifier.element,
    final PropertyAccess access => access.propertyName.element,
    _ => null,
  };

  Map<String, Object?>? _evalSchemaShape(Expression expression) {
    final Map<String, Object?>? result = _evalSchemaShapeInner(expression);
    return result;
  }

  Map<String, Object?>? _evalSchemaShapeInner(Expression expression) {
    // A reference to a `ComponentApi` variable is the entry point from an
    // annotation argument: resolve the initializer and read the `schema:`
    // argument out of the creation it points at.
    if (_isComponentApiReference(expression)) {
      final Expression? initializer = _initializerFor(expression);
      if (initializer == null) return null;
      final Map<String, Object?>? viaApi = _evalComponentApiShape(initializer);
      if (viaApi != null) return viaApi;
      // Not itself a readable creation; evaluate it as a schema expression.
      return _evalSchemaExpression(initializer);
    }
    switch (expression) {
      case final InstanceCreationExpression creation:
        return _evalCreation(creation);
      case final FunctionInvocation invocation:
        return _evalInvocation(invocation);
      // Const object creation resolves to a synthetic `MethodInvocation` whose
      // target is null and whose method name is the class/constructor name.
      case final MethodInvocation invocation when invocation.target == null:
        final String constructor = invocation.methodName.name;
        if (constructor == componentApiName) {
          return _evalComponentApiArguments(invocation.argumentList);
        }
        if (_isSchemaFactoryName(constructor)) {
          return _evalSchemaFactory(constructor, invocation.argumentList);
        }
        return null;
      // `Schema.fromMap({...})` is the extension type's representation
      // constructor: the analyzer resolves it to a synthetic `MethodInvocation`,
      // not a `FunctionInvocation`, so it must be matched here too.
      case final MethodInvocation invocation
          when _isSchemaFactoryInvocation(invocation):
        return _evalSchemaFactory(
          _schemaFactoryName(invocation)!,
          invocation.argumentList,
        );
      case final PrefixedIdentifier prefixed:
        return _evalNamedReference(prefixed.identifier.name, prefixed);
      case final SimpleIdentifier simple:
        return _evalNamedReference(simple.name, simple);
      case final SetOrMapLiteral literal:
        return _evalMapLiteral(literal);
      default:
        return null;
    }
  }

  static const Set<String> _schemaFactoryNames = <String>{
    'fromMap',
    'object',
    'string',
    'number',
    'integer',
    'boolean',
    'list',
    'combined',
    'nil',
    'any',
    'fromBoolean',
  };

  static bool _isSchemaFactoryName(String name) =>
      _schemaFactoryNames.contains(name);

  /// The `Schema.<factory>` name when [invocation] is a `Schema` factory call,
  /// else `null`.
  static String? _schemaFactoryName(MethodInvocation invocation) {
    final Expression? target = invocation.target;
    if (target is SimpleIdentifier && target.name == 'Schema') {
      return invocation.methodName.name;
    }
    return null;
  }

  static bool _isSchemaFactoryInvocation(MethodInvocation invocation) =>
      _schemaFactoryName(invocation) != null;

  /// Whether [expression] is a reference (identifier or prefixed name) to a
  /// variable whose declared type is `ComponentApi`.
  bool _isComponentApiReference(Expression expression) {
    final Element? element = switch (expression) {
      final SimpleIdentifier simple => simple.element,
      final PrefixedIdentifier prefixed => prefixed.identifier.element,
      final PropertyAccess access => access.propertyName.element,
      _ => null,
    };
    if (element is! VariableElement) return false;
    return element.type.element?.name == componentApiName;
  }

  /// The resolved initializer of the declaration [expression] references, or
  /// `null` when it is not such a reference or the initializer is unreadable.
  Expression? _initializerFor(Expression expression) {
    final String? name = switch (expression) {
      final SimpleIdentifier simple => simple.name,
      final PrefixedIdentifier prefixed => prefixed.identifier.name,
      final PropertyAccess access => access.propertyName.name,
      _ => null,
    };
    if (name == null) return null;
    return _reader.initializerOf(name, _fromLibrary);
  }

  /// Reads the `schema:` argument of a `ComponentApi(...)` creation that a
  /// variable reference resolved to, evaluating it as a schema expression. The
  /// creation's `name:` is never read: the annotation carries the component name
  /// as its own `apiName`.
  Map<String, Object?>? _evalComponentApiShape(Expression initializer) {
    switch (initializer) {
      case final InstanceCreationExpression creation:
        return _evalComponentApiCreation(creation);
      case final MethodInvocation invocation
          when invocation.target == null &&
              invocation.methodName.name == componentApiName:
        return _evalComponentApiArguments(invocation.argumentList);
      default:
        // Itself a reference to another ComponentApi variable/expression.
        return _evalSchemaExpression(initializer);
    }
  }

  Map<String, Object?>? _evalNamedReference(String name, Expression site) {
    // `CommonSchemasV1.*` / `CommonSchemas.*` / a local `final Schema` —
    // resolve the declaration's initializer.
    final Expression? initializer = _reader.initializerOf(name, _fromLibrary);
    if (initializer != null) {
      final Map<String, Object?>? evaluated = _evalSchemaExpression(
        initializer,
      );
      if (evaluated != null) return evaluated;
    }
    return commonSchemaFallback(name, site: site);
  }

  Map<String, Object?>? _evalComponentApiCreation(
    InstanceCreationExpression creation,
  ) {
    final String typeName = creation.constructorName.type.name.lexeme;
    if (typeName != componentApiName) return null;
    return _evalComponentApiArguments(creation.argumentList);
  }

  /// The `schema:` argument of a `ComponentApi(...)` argument list, evaluated.
  Map<String, Object?>? _evalComponentApiArguments(ArgumentList argumentList) {
    final Map<String, Expression> named = _namedArguments(argumentList);
    final Expression? schema = named['schema'];
    if (schema == null) return null;
    return _evalSchemaExpression(schema);
  }

  Map<String, Object?>? _evalCreation(InstanceCreationExpression creation) {
    final String typeName = creation.constructorName.type.name.lexeme;
    final String? factory = creation.constructorName.name?.name;
    // `Schema.*` factories.
    if (typeName == 'Schema') {
      return _evalSchemaFactory(factory ?? 'fromMap', creation.argumentList);
    }
    // A reference to a `final ComponentApi` resolves to its creation.
    if (typeName == componentApiName) {
      return _evalComponentApiCreation(creation);
    }
    // `_withRef(...)` is a top-level function, but a prefixed library can make
    // the analyzer record it as an unnamed constructor of a same-named class.
    if (factory == null && _isWithRef(creation.constructorName.element)) {
      return _evalWithRef(creation.argumentList);
    }
    return null;
  }

  /// Whether [element] is the private `_withRef(Schema, String)` helper that
  /// tags a schema with its `commonTypesRef` marker, as a function or as the
  /// same-named unnamed constructor the analyzer may report for it.
  bool _isWithRef(Element? element) {
    if (element is FunctionTypedElement) return element.name == '_withRef';
    if (element is ConstructorElement && element.name == '') {
      final InterfaceElement? type =
          element.enclosingElement as InterfaceElement?;
      return type?.name == '_withRef';
    }
    return false;
  }

  /// Evaluates `_withRef(<schema>, '<Name>')`: evaluate the first positional
  /// argument and stamp the `commonTypesRef` marker with the second. The marker
  /// is only added when the inner schema does not already carry one, so the
  /// *outermost* `_withRef` wins.
  Map<String, Object?>? _evalWithRef(ArgumentList arguments) {
    final List<Expression> positional = _positionalArguments(arguments);
    if (positional.length < 2) return null;
    final Map<String, Object?>? schema = _evalSchemaExpression(positional[0]);
    final String? name = _stringValue(positional[1]);
    if (schema == null || name == null) return null;
    if (schema.containsKey(kCommonTypesRef)) return schema;
    return <String, Object?>{...schema, ...commonTypesRef(name)};
  }

  Map<String, Object?>? _evalInvocation(FunctionInvocation invocation) {
    final Expression callee = invocation.unParenthesized;
    final String? factory = switch (callee) {
      final PrefixedIdentifier prefixed when prefixed.prefix.name == 'Schema' =>
        prefixed.identifier.name,
      // `_withRef(Schema.<factory>(...), 'Name')` inside `CommonSchemas*`.
      final SimpleIdentifier simple when simple.name == '_withRef' =>
        '_withRef',
      _ => null,
    };
    if (factory == null) return null;
    if (factory == '_withRef') return _evalWithRef(invocation.argumentList);
    return _evalSchemaFactory(factory, invocation.argumentList);
  }

  Map<String, Object?>? _evalSchemaFactory(
    String factory,
    ArgumentList arguments,
  ) {
    final Map<String, Expression> named = _namedArguments(arguments);
    switch (factory) {
      case 'fromMap':
        final Expression? map = _positionalArguments(arguments).firstOrNull;
        if (map is SetOrMapLiteral) return _evalMapLiteral(map);
        // A named reference to a map variable: evaluate the referenced
        // declaration's initializer.
        if (map != null) return _evalSchemaExpression(map);
        return null;
      case 'object':
        return _evalObjectFactory(named);
      case 'string':
        return _evalScalarFactory('string', named, {
          'enum': 'enumValues',
          'const': 'constValue',
          'pattern': 'pattern',
          'format': 'format',
          'minLength': 'minLength',
          'maxLength': 'maxLength',
        });
      case 'number':
        return _evalScalarFactory('number', named, {
          'minimum': 'minimum',
          'maximum': 'maximum',
        });
      case 'integer':
        return _evalScalarFactory('integer', named, {
          'minimum': 'minimum',
          'maximum': 'maximum',
        });
      case 'boolean':
        return <String, Object?>{'type': 'boolean'};
      case 'list':
        final Expression? items = named['items'];
        final Map<String, Object?>? itemsSchema = items == null
            ? null
            : _evalSchemaExpression(items);
        return <String, Object?>{
          'type': 'array',
          ...(itemsSchema != null ? {'items': itemsSchema} : {}),
        };
      case 'combined':
        return _evalCombinedFactory(named);
      default:
        return null;
    }
  }

  Map<String, Object?> _evalObjectFactory(Map<String, Expression> named) {
    final Map<String, Object?> result = <String, Object?>{'type': 'object'};
    if (named['properties'] case final SetOrMapLiteral properties) {
      final Map<String, Object?> evaluated = <String, Object?>{};
      for (final MapLiteralEntry entry
          in properties.elements.whereType<MapLiteralEntry>()) {
        final String? key = _stringValue(entry.key);
        final Map<String, Object?>? value = _evalSchemaExpression(entry.value);
        if (key != null && value != null) evaluated[key] = value;
      }
      result['properties'] = evaluated;
    }
    if (named['required'] case final ListLiteral required) {
      result['required'] = <Object?>[
        for (final CollectionElement element in required.elements)
          if (_stringValue(element as Expression) case final String name) name,
      ];
    }
    return result;
  }

  Map<String, Object?> _evalScalarFactory(
    String type,
    Map<String, Expression> named,
    Map<String, String> carried,
  ) {
    final Map<String, Object?> result = <String, Object?>{'type': type};
    for (final MapEntry<String, String> field in carried.entries) {
      if (named[field.value] case final Expression expression) {
        final Object? value = _literalValue(expression);
        if (value != null) result[field.key] = value;
      }
    }
    return result;
  }

  Map<String, Object?> _evalCombinedFactory(Map<String, Expression> named) {
    final Map<String, Object?> result = <String, Object?>{};
    for (final String keyword in const ['oneOf', 'anyOf', 'allOf']) {
      if (named[keyword] case final ListLiteral members) {
        result[keyword] = <Object?>[
          for (final CollectionElement element in members.elements)
            if (_evalSchemaExpression(element as Expression)
                case final Map<String, Object?> schema)
              schema,
        ];
      }
    }
    return result;
  }

  Map<String, Object?>? _evalMapLiteral(SetOrMapLiteral literal) {
    final Map<String, Object?> result = <String, Object?>{};
    for (final MapLiteralEntry entry
        in literal.elements.whereType<MapLiteralEntry>()) {
      final String? key = _stringValue(entry.key);
      if (key == null) return null;
      // A `null` literal value is legitimate JSON-Schema content; only an
      // *unevaluable* expression is a failure.
      if (!_isLiteralExpression(entry.value)) return null;
      result[key] = _literalValue(entry.value);
    }
    return result;
  }

  static bool _isLiteralExpression(Expression expression) =>
      expression is TypedLiteral ||
      expression is StringLiteral ||
      expression is IntegerLiteral ||
      expression is DoubleLiteral ||
      expression is BooleanLiteral ||
      expression is NullLiteral ||
      (expression is PrefixExpression &&
          expression.operator.type.name == 'MINUS' &&
          _isLiteralExpression(expression.operand));
  Object? _literalValue(Expression expression) {
    switch (expression) {
      case final StringLiteral literal:
        return literal.stringValue;
      case final IntegerLiteral literal:
        return literal.value;
      case final DoubleLiteral literal:
        return literal.value;
      case final BooleanLiteral literal:
        return literal.value;
      case final NullLiteral _:
        return null;
      case final ListLiteral list:
        return <Object?>[
          for (final CollectionElement element in list.elements)
            _literalValue(element as Expression),
        ];
      case final SetOrMapLiteral map:
        return _evalMapLiteral(map);
      case final PrefixExpression prefix
          when prefix.operator.type.name == 'MINUS':
        final Object? value = _literalValue(prefix.operand);
        return value is num ? -value : null;
      default:
        return null;
    }
  }

  String? _stringValue(Expression expression) => switch (expression) {
    final StringLiteral literal => literal.stringValue,
    _ => null,
  };

  Map<String, Expression> _namedArguments(ArgumentList arguments) {
    final Map<String, Expression> named = <String, Expression>{};
    for (final NamedArgument argument
        in arguments.arguments.whereType<NamedArgument>()) {
      final String key = argument.name.lexeme;
      named[key] = argument.argumentExpression;
    }
    return named;
  }

  List<Expression> _positionalArguments(ArgumentList arguments) => arguments
      .arguments
      .whereType<Argument>()
      .where((Argument a) => a is! NamedArgument)
      .map((Argument a) => a.argumentExpression)
      .toList();
}

/// The hardcoded shapes of the `CommonSchemas`/`CommonSchemasV1` members, keyed
/// by member name. Used only when the `a2ui_core` source cannot be parsed
/// through the element model. Mirrors `a2ui_core` 0.7.0 `common_schemas.dart`.
Map<String, Object?>? commonSchemaFallback(
  String memberName, {
  Expression? site,
}) {
  Map<String, Object?> ref(String name) => commonTypesRef(name);
  Map<String, Object?> binding() => <String, Object?>{
    'type': 'object',
    'properties': <String, Object?>{
      '@path': <String, Object?>{'type': 'string'},
    },
    'required': <Object?>['@path'],
    ...ref('DataBinding'),
  };
  Map<String, Object?> call() => <String, Object?>{
    'type': 'object',
    'properties': <String, Object?>{
      '@call': <String, Object?>{'type': 'string'},
    },
    'required': <Object?>['@call'],
    ...ref('FunctionCall'),
  };
  Map<String, Object?> dynamicRef(String type, String name) =>
      <String, Object?>{
        'oneOf': <Object?>[
          <String, Object?>{'type': type},
          binding(),
          call(),
        ],
        ...ref(name),
      };

  return switch (memberName) {
    'dataBinding' => binding(),
    'functionCall' => call(),
    'dynamicString' => dynamicRef('string', 'DynamicString'),
    'dynamicNumber' => dynamicRef('number', 'DynamicNumber'),
    'dynamicBoolean' => dynamicRef('boolean', 'DynamicBoolean'),
    'dynamicStringList' => <String, Object?>{
      'oneOf': <Object?>[
        <String, Object?>{
          'type': 'array',
          'items': <String, Object?>{'type': 'string'},
        },
        binding(),
        call(),
      ],
      ...ref('DynamicStringList'),
    },
    'dynamicValue' => <String, Object?>{
      'oneOf': <Object?>[
        <String, Object?>{'type': 'string'},
        <String, Object?>{'type': 'number'},
        <String, Object?>{'type': 'boolean'},
        <String, Object?>{'type': 'array'},
        binding(),
        call(),
      ],
      ...ref('DynamicValue'),
    },
    'childList' => <String, Object?>{
      'anyOf': <Object?>[
        <String, Object?>{'type': 'array', 'items': ref('ComponentId')},
        <String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            'componentId': ref('ComponentId'),
            'path': <String, Object?>{'type': 'string'},
          },
          'required': <Object?>['componentId', 'path'],
        },
      ],
      ...ref('ChildList'),
    },
    'child' => ref('Child'),
    'componentId' => ref('ComponentId'),
    'action' => <String, Object?>{
      'anyOf': <Object?>[
        <String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            'event': <String, Object?>{'type': 'object'},
          },
          'required': <Object?>['event'],
        },
        <String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{'functionCall': call()},
          'required': <Object?>['functionCall'],
        },
      ],
      ...ref('Action'),
    },
    _ => null,
  };
}
