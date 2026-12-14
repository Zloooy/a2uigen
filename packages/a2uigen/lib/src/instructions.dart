/// Assembles the LLM instructions fragment for a generated catalog.
library;

import 'props_model.dart';

const String _kProtocolFragment = '''
Protocol:
- A data binding uses the `@path` key (not `path`).
- A function call uses the `@call` form.
- A bound prop re-renders the component when the path changes.''';

/// Assembles the catalog instructions from the preamble and the registered
/// component/function contracts.
String assembleCatalogInstructions({
  required String? preamble,
  required List<PropsModel> components,
  required List<FunctionModel> functions,
}) {
  final StringBuffer out = StringBuffer();
  if (preamble != null && preamble.isNotEmpty) {
    out.writeln(preamble);
    out.writeln();
  }
  out.writeln(_kProtocolFragment);
  for (final PropsModel component in components) {
    out.writeln();
    _writeComponentBlock(out, component);
  }
  for (final FunctionModel function in functions) {
    out.writeln();
    _writeFunctionBlock(out, function);
  }
  return out.toString().trimRight();
}

void _writeComponentBlock(StringBuffer out, PropsModel component) {
  out.writeln('Component: ${component.componentName}');
  if (component.description != null) {
    out.writeln('Description: ${component.description}');
  }
  if (component.allowedParents case final List<String> parents
      when parents.isNotEmpty) {
    out.writeln('Allowed parents: ${parents.join(', ')}');
  }
  if (component.allowedChildren case final List<String> children) {
    out.writeln(
      'Allowed children: ${children.isEmpty ? '(none)' : children.join(', ')}',
    );
  } else if (component.allowAnyChild) {
    out.writeln('Allowed children: (any)');
  }
  if (component.fields.isEmpty) {
    out.writeln('Properties: (none)');
    return;
  }
  out.writeln('Properties:');
  for (final PropFieldEntry field in component.fields) {
    _writePropLine(out, field);
  }
}

void _writeFunctionBlock(StringBuffer out, FunctionModel function) {
  out.writeln('Function: ${function.functionName}');
  if (function.description != null) {
    out.writeln('Description: ${function.description}');
  }
  out.writeln('Return type: ${_returnTypeLabel(function.returnType)}');
  if (function.allowedCallers case final AllowedCallers callers) {
    out.writeln('Allowed callers: ${callers.name}');
  }
  if (function.requiresUserActivation case final bool requires when requires) {
    out.writeln('Requires user activation: true');
  }
  if (function.fields.isEmpty) {
    out.writeln('Arguments: (none)');
    return;
  }
  out.writeln('Arguments:');
  for (final PropFieldEntry arg in function.fields) {
    _writePropLine(out, arg);
  }
}

void _writePropLine(StringBuffer out, PropFieldEntry field) {
  final List<String> parts = <String>[];
  parts.add(field.required ? 'required' : 'optional');
  parts.add(_propKindLabel(field));
  if (field.kind == PropFieldKind.writable) {
    parts.add('writable');
  }
  if (field.calls != null && field.calls!.isNotEmpty) {
    final String names = field.calls!.map((spec) => spec.name).join(', ');
    parts.add('call: $names');
  }
  if (field.enumWireValues.isNotEmpty) {
    parts.add('values: [${field.enumWireValues.join(', ')}]');
  }
  final String meta = parts.join(', ');
  final String desc = field.description == null ? '' : ': ${field.description}';
  out.writeln('- ${field.name} ($meta)$desc');
}

String _propKindLabel(PropFieldEntry field) {
  return switch (field.kind) {
    PropFieldKind.string => 'string',
    PropFieldKind.number => field.isInteger ? 'integer' : 'number',
    PropFieldKind.boolean => 'boolean',
    PropFieldKind.stringList => 'list<string>',
    PropFieldKind.booleanList => 'list<boolean>',
    PropFieldKind.numberList =>
      field.isInteger ? 'list<integer>' : 'list<number>',
    PropFieldKind.writable => switch (field.scalar?.name) {
      'string' => 'string',
      'boolean' => 'boolean',
      _ => field.isInteger ? 'integer' : 'number',
    },
    PropFieldKind.enumerated => 'enum',
    PropFieldKind.child => 'child',
    PropFieldKind.childList => 'children',
    PropFieldKind.action => 'action',
    PropFieldKind.nestedProps => 'object',
    PropFieldKind.arrayOfNestedProps => 'list<object>',
    PropFieldKind.any => 'any',
    PropFieldKind.dynamicValue => 'dynamicValue',
  };
}

String _returnTypeLabel(A2uiReturnType type) {
  return switch (type) {
    A2uiReturnType.string => 'string',
    A2uiReturnType.number => 'number',
    A2uiReturnType.boolean => 'boolean',
    A2uiReturnType.array => 'array',
    A2uiReturnType.object => 'object',
    A2uiReturnType.validationResult => 'validationResult',
    A2uiReturnType.any => 'any',
    A2uiReturnType.void_ => 'void',
  };
}
