/// Loads A2UI catalog JSON documents for `props_from_schema`.
///
/// Each document is parsed as JSON, linted with [lintCatalog] (error-severity
/// findings stop the run), then decoded with [Catalog.fromJson]. The authored
/// component schemas and function argument schemas are exposed for the props
/// emitter.
library;

import 'dart:convert';

import 'package:a2ui_cli/a2ui_cli.dart';
import 'package:a2ui_core/a2ui_core.dart';

/// A component schema read from a catalog document.
class LoadedComponent {
  /// Creates a loaded component.
  const LoadedComponent({
    required this.name,
    required this.schema,
    this.description,
  });

  /// The component name.
  final String name;

  /// The authored schema map (`ComponentApi.schema.value`).
  final Map<String, Object?> schema;

  /// Optional description, when the schema carries one.
  final String? description;
}

/// A function argument schema read from a catalog document.
class LoadedFunction {
  /// Creates a loaded function.
  const LoadedFunction({required this.name, required this.argumentSchema});

  /// The function name.
  final String name;

  /// The authored argument schema map (`FunctionApi.argumentSchema.value`).
  final Map<String, Object?> argumentSchema;
}

/// The schemas extracted from one catalog document.
class LoadedCatalog {
  /// Creates a loaded catalog result.
  const LoadedCatalog({
    required this.path,
    required this.catalog,
    required this.components,
    required this.functions,
  });

  /// The source path, used in diagnostics.
  final String path;

  /// The decoded catalog API (used for CatalogAnalyzer typing, D22).
  final CatalogApi catalog;

  /// Components in document order.
  final List<LoadedComponent> components;

  /// Functions in document order.
  final List<LoadedFunction> functions;
}

/// Reads [source] as a catalog JSON document from [path].
///
/// Runs [lintCatalog] first. Any finding at [LintSeverity.error] is printed to
/// [stderr] with its JSON pointer and this returns `null` (the caller should
/// exit with code 66). A malformed document is also reported to [stderr] and
/// returns `null`.
///
/// On success returns the catalog's components and functions with their
/// authored schemas.
LoadedCatalog? loadCatalogDocument(
  String source, {
  required String path,
  required void Function(String message) stderr,
}) {
  final Object? decoded;
  try {
    decoded = jsonDecode(source);
  } on FormatException catch (error) {
    stderr('The catalog file "$path" is not valid JSON: ${error.message}');
    return null;
  }
  if (decoded is! Map<String, Object?>) {
    if (decoded is Map) {
      // Coerce to string-keyed map for lint/fromJson.
      final Map<String, Object?> coerced = <String, Object?>{
        for (final MapEntry<Object?, Object?> entry in decoded.entries)
          if (entry.key is String) entry.key! as String: entry.value,
      };
      return _loadDecoded(coerced, path: path, stderr: stderr);
    }
    stderr(
      'The catalog file "$path" must contain a JSON object (a catalog '
      'document).',
    );
    return null;
  }

  return _loadDecoded(decoded, path: path, stderr: stderr);
}

LoadedCatalog? _loadDecoded(
  Map<String, Object?> json, {
  required String path,
  required void Function(String message) stderr,
}) {
  final List<CatalogLintFinding> findings = lintCatalog(json);
  final List<CatalogLintFinding> errors = <CatalogLintFinding>[
    for (final CatalogLintFinding finding in findings)
      if (finding.severity == LintSeverity.error) finding,
  ];
  if (errors.isNotEmpty) {
    for (final CatalogLintFinding finding in errors) {
      final String pointer = finding.path ?? '';
      stderr('Lint error in "$path" at $pointer: ${finding.message}');
    }
    return null;
  }

  final CatalogApi catalog;
  try {
    catalog = Catalog.fromJson(json);
  } on A2uiError catch (error) {
    stderr('Cannot read catalog "$path": ${error.message}');
    return null;
  } on Object catch (error) {
    stderr('Cannot read catalog "$path": $error');
    return null;
  }

  return LoadedCatalog(
    path: path,
    catalog: catalog,
    components: <LoadedComponent>[
      for (final MapEntry<String, ComponentApi> entry
          in catalog.components.entries)
        LoadedComponent(
          name: entry.key,
          schema: _stringKeyedMap(entry.value.schema.value),
          description: _descriptionOf(entry.value.schema.value),
        ),
    ],
    functions: <LoadedFunction>[
      for (final MapEntry<String, FunctionApi> entry
          in catalog.functions.entries)
        LoadedFunction(
          name: entry.key,
          argumentSchema: _stringKeyedMap(entry.value.argumentSchema.value),
        ),
    ],
  );
}

String? _descriptionOf(Object? schema) {
  if (schema is Map) {
    final Object? description = schema['description'];
    if (description is String) return description;
  }
  return null;
}

Map<String, Object?> _stringKeyedMap(Object? value) {
  if (value is Map<String, Object?>) return value;
  if (value is Map) {
    return <String, Object?>{
      for (final MapEntry<Object?, Object?> entry in value.entries)
        if (entry.key is String) entry.key! as String: entry.value,
    };
  }
  return const <String, Object?>{};
}
