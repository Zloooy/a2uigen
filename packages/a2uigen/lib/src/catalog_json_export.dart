/// Exports `@A2uiGenCatalog` definitions from a Dart project as A2UI catalog JSON
/// documents.
///
/// Static analysis only: the project is resolved with an
/// [AnalysisContextCollection] over the on-disk package config and no user code
/// is executed.
library;

import 'dart:convert';
import 'dart:io' as io;

import 'package:a2ui_core/a2ui_core.dart' as core;
import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/file_system/physical_file_system.dart';
import 'package:json_schema_builder/json_schema_builder.dart';
import 'package:path/path.dart' as p;
import 'package:source_gen/source_gen.dart';

import 'annotation_checkers.dart';
import 'code_emitter.dart';
import 'props_generator.dart';
import 'props_model.dart';
import 'schema_emitter.dart';

/// The result of [generateCatalogJson].
class CatalogJsonExportResult {
  /// Creates a result.
  CatalogJsonExportResult({required List<CatalogJsonExportEntry> exports})
    : exports = List<CatalogJsonExportEntry>.unmodifiable(exports);

  /// One entry per exported catalog, in deterministic order.
  final List<CatalogJsonExportEntry> exports;
}

/// One exported catalog document.
class CatalogJsonExportEntry {
  /// Creates an entry.
  CatalogJsonExportEntry({
    required this.catalogId,
    required this.definitionClassName,
    required this.sourcePath,
    required this.outputPath,
  });

  /// The `@A2uiGenCatalog(id:)` value / exported catalog id.
  final String catalogId;

  /// The definition class name.
  final String definitionClassName;

  /// The definition's source file path.
  final String sourcePath;

  /// The written JSON document path.
  final String outputPath;
}

/// Invalid arguments or an unreadable project/catalog selection.
class CatalogJsonExportException implements Exception {
  /// Creates an exception.
  CatalogJsonExportException(this.message, {List<String>? diagnostics})
    : diagnostics = List<String>.unmodifiable(diagnostics ?? <String>[message]);

  /// Human-readable error.
  final String message;

  /// Diagnostic messages.
  final List<String> diagnostics;

  @override
  String toString() => 'CatalogJsonExportException: $message';
}

/// A catalog that cannot be exported.
class CatalogJsonExportFailure implements Exception {
  /// Creates a failure.
  CatalogJsonExportFailure(this.message, {required this.sourcePath});

  /// Human-readable error.
  final String message;

  /// The offending catalog's source path.
  final String sourcePath;

  @override
  String toString() => 'CatalogJsonExportFailure($sourcePath): $message';
}

/// Scans [projectDirectory] for `@A2uiGenCatalog` definitions and writes one A2UI
/// catalog JSON document per selected catalog into [outputDirectory].
///
/// The project must have a resolved `.dart_tool/package_config.json`. Analysis
/// is static only; no user code is executed.
///
/// Optional metadata overrides ([titleOverride], [descriptionOverride],
/// [protocolVersionOverride]) apply only to catalogs selected for this run and
/// take precedence over metadata declared in source.
Future<CatalogJsonExportResult> generateCatalogJson({
  required String projectDirectory,
  required String outputDirectory,
  List<String> catalogSelectors = const [],
  bool pretty = true,
  String? titleOverride,
  String? descriptionOverride,
  String? protocolVersionOverride,
  void Function(String)? onWarning,
}) async {
  final String projectPath = p.normalize(p.absolute(projectDirectory));
  final String outputPath = p.normalize(p.absolute(outputDirectory));

  final io.Directory projectDir = io.Directory(projectPath);
  if (!projectDir.existsSync()) {
    throw CatalogJsonExportException(
      'Project directory does not exist: "$projectPath".',
    );
  }
  final io.File packageConfig = io.File(
    p.join(projectPath, '.dart_tool', 'package_config.json'),
  );
  if (!packageConfig.existsSync()) {
    throw CatalogJsonExportException(
      'Missing package config: "${packageConfig.path}". '
      'Run `dart pub get` or `flutter pub get` in the project directory to '
      'generate .dart_tool/package_config.json.',
    );
  }

  _normalizePackageConfig(projectPath);
  final List<_ResolvedCatalog> catalogs = await _discoverCatalogs(projectPath);
  if (catalogs.isEmpty) {
    throw CatalogJsonExportException(
      'No @A2uiGenCatalog definitions found in "$projectPath".',
    );
  }

  final List<_ResolvedCatalog> selected = _selectCatalogs(
    catalogs,
    catalogSelectors,
  );

  // Build all documents first; fail-the-run means no partial JSON on disk.
  final List<_ExportDocument> documents = <_ExportDocument>[];
  for (final _ResolvedCatalog catalog in selected) {
    documents.add(
      _buildDocument(
        catalog,
        titleOverride: titleOverride,
        descriptionOverride: descriptionOverride,
        protocolVersionOverride: protocolVersionOverride,
      ),
    );
  }

  io.Directory(outputPath).createSync(recursive: true);

  final List<_PlannedWrite> planned = _planWrites(
    documents,
    outputPath,
    onWarning: onWarning,
  );

  final List<CatalogJsonExportEntry> entries = <CatalogJsonExportEntry>[];
  for (final _PlannedWrite write in planned) {
    final String encoded = _encodeJson(write.document, pretty: pretty);
    io.File(write.outputPath).writeAsStringSync(encoded);
    entries.add(
      CatalogJsonExportEntry(
        catalogId: write.catalogId,
        definitionClassName: write.definitionClassName,
        sourcePath: write.sourcePath,
        outputPath: write.outputPath,
      ),
    );
  }

  return CatalogJsonExportResult(exports: entries);
}

class _ResolvedCatalog {
  _ResolvedCatalog({
    required this.element,
    required this.catalogId,
    required this.definitionClassName,
    required this.sourcePath,
  });

  final InterfaceElement element;
  final String catalogId;
  final String definitionClassName;
  final String sourcePath;
}

class _ExportDocument {
  _ExportDocument({
    required this.catalogId,
    required this.definitionClassName,
    required this.sourcePath,
    required this.document,
  });

  final String catalogId;
  final String definitionClassName;
  final String sourcePath;
  final Map<String, Object?> document;
}

class _PlannedWrite {
  _PlannedWrite({
    required this.catalogId,
    required this.definitionClassName,
    required this.sourcePath,
    required this.outputPath,
    required this.document,
  });

  final String catalogId;
  final String definitionClassName;
  final String sourcePath;
  final String outputPath;
  final Map<String, Object?> document;
}

Future<List<_ResolvedCatalog>> _discoverCatalogs(String projectPath) async {
  final AnalysisContextCollection collection = AnalysisContextCollection(
    includedPaths: <String>[projectPath],
    resourceProvider: PhysicalResourceProvider.INSTANCE,
    sdkPath: _dartSdkPath(),
  );

  final List<_ResolvedCatalog> catalogs = <_ResolvedCatalog>[];
  final Set<String> seen = <String>{};

  for (final context in collection.contexts) {
    for (final String filePath in context.contextRoot.analyzedFiles()) {
      if (!filePath.endsWith('.dart')) continue;
      if (_isIgnoredPath(filePath, projectPath)) continue;
      final SomeResolvedUnitResult unitResult = await context.currentSession
          .getResolvedUnit(filePath);
      if (unitResult is! ResolvedUnitResult) continue;
      final LibraryElement library = unitResult.libraryElement;
      for (final InterfaceElement klass in library.classes) {
        if (!_hasA2uiGenCatalogAnnotation(klass, unitResult)) continue;
        final String sourcePath = _sourcePathOf(klass);
        if (!_isWithin(sourcePath, projectPath) &&
            !_isWithin(filePath, projectPath)) {
          continue;
        }
        final String key = '${klass.library.uri}::${klass.name}';
        if (!seen.add(key)) continue;
        final String catalogId = _readCatalogId(klass) ?? '';
        catalogs.add(
          _ResolvedCatalog(
            element: klass,
            catalogId: catalogId,
            definitionClassName: klass.name ?? '',
            sourcePath: p.normalize(p.absolute(sourcePath)),
          ),
        );
      }
    }
  }

  catalogs.sort((a, b) {
    final int byPath = a.sourcePath.compareTo(b.sourcePath);
    if (byPath != 0) return byPath;
    return a.definitionClassName.compareTo(b.definitionClassName);
  });
  return catalogs;
}

bool _isIgnoredPath(String filePath, String projectPath) {
  final String relative = p.relative(filePath, from: projectPath);
  final String normalized = p.posix.normalize(relative.replaceAll(r'\', '/'));
  if (normalized.startsWith('.dart_tool/') ||
      normalized == '.dart_tool' ||
      normalized.startsWith('build/') ||
      normalized == 'build' ||
      normalized.startsWith('.git/') ||
      normalized == '.git') {
    return true;
  }
  return false;
}

bool _isWithin(String filePath, String projectPath) {
  final String absFile = p.normalize(p.absolute(filePath));
  final String absProject = p.normalize(p.absolute(projectPath));
  return p.isWithin(absProject, absFile) || p.equals(absProject, absFile);
}

String _sourcePathOf(InterfaceElement element) {
  return element.firstFragment.libraryFragment.source.fullName;
}

String? _readCatalogId(InterfaceElement element) {
  for (final ElementAnnotation meta in element.metadata.annotations) {
    final InterfaceElement? marker = annotationTypeClassOf(meta);
    if (marker == null || !a2uiCatalogChecker.isExactly(marker)) continue;
    final value = meta.computeConstantValue();
    final String? id = value?.getField('id')?.toStringValue();
    if (id != null) return id;
  }
  return null;
}

List<_ResolvedCatalog> _selectCatalogs(
  List<_ResolvedCatalog> catalogs,
  List<String> selectors,
) {
  if (selectors.isEmpty) return catalogs;
  final List<_ResolvedCatalog> selected = <_ResolvedCatalog>[];
  for (final String selector in selectors) {
    final List<_ResolvedCatalog> matches = catalogs
        .where(
          (c) => c.definitionClassName == selector || c.catalogId == selector,
        )
        .toList();
    if (matches.isEmpty) {
      throw CatalogJsonExportException(
        'Selector "$selector" matched no @A2uiGenCatalog definition.',
      );
    }
    for (final _ResolvedCatalog match in matches) {
      if (!selected.contains(match)) selected.add(match);
    }
  }
  selected.sort((a, b) {
    final int byPath = a.sourcePath.compareTo(b.sourcePath);
    if (byPath != 0) return byPath;
    return a.definitionClassName.compareTo(b.definitionClassName);
  });
  return selected;
}

_ExportDocument _buildDocument(
  _ResolvedCatalog catalog, {
  String? titleOverride,
  String? descriptionOverride,
  String? protocolVersionOverride,
}) {
  final CatalogModel model = _readCatalogModel(catalog);
  final SchemaEmitter emitter = SchemaEmitter();
  final Map<String, Object?> definitions = <String, Object?>{};

  final List<core.ComponentApi> components = <core.ComponentApi>[];
  for (final PropsModel component in model.components) {
    final Map<String, Object?> schema = emitter.emit(component);
    _mergeDefs(definitions, emitter.lastCatalogDefinitions);
    components.add(
      core.ComponentApi(
        name: component.componentName,
        schema: Schema.fromMap(schema),
        allowedParents: component.allowedParents,
        allowedChildren: component.allowedChildren,
      ),
    );
  }

  final List<core.FunctionApi> functions = <core.FunctionApi>[];
  for (final FunctionModel function in model.functions) {
    final Map<String, Object?> schema = emitter.emitArgs(function);
    _mergeDefs(definitions, emitter.lastCatalogDefinitions);
    functions.add(
      core.FunctionApi(
        name: function.functionName,
        argumentSchema: Schema.fromMap(schema),
        returnType: function.returnType,
        description: function.description,
        allowedCallers: function.allowedCallers,
        requiresUserActivation: function.requiresUserActivation,
      ),
    );
  }

  // Ensure Weight def is present when schemas reference it. Component emission
  // records it; this covers edge cases.
  if (definitions.isEmpty && components.isNotEmpty) {
    final SchemaEmitter probe = SchemaEmitter();
    probe.emit(
      PropsModel(
        componentName: '_WeightProbe',
        propsClassName: '_WeightProbeProps',
        componentClassName: '_WeightProbeComponent',
        componentBaseName: r'$_WeightProbeComponent',
        builderName: '',
        fields: const <PropFieldEntry>[],
      ),
    );
    _mergeDefs(definitions, probe.lastCatalogDefinitions);
  }

  final String? effectiveProtocolVersion =
      protocolVersionOverride ?? model.protocolVersion;
  final bool declaresProtocolVersion = effectiveProtocolVersion != null;
  final core.A2uiProtocolVersion protocolVersion = declaresProtocolVersion
      ? (core.A2uiProtocolVersion.tryParseSemVer(effectiveProtocolVersion) ??
            core.A2uiProtocolVersion.v1_0)
      : core.A2uiProtocolVersion.v1_0;

  final core.Catalog<core.ComponentApi, core.FunctionApi> a2uiCatalog =
      core.Catalog<core.ComponentApi, core.FunctionApi>(
        id: model.catalogId,
        components: components,
        functions: functions,
        title: titleOverride ?? model.title,
        description: descriptionOverride ?? model.description,
        protocolVersion: protocolVersion,
        declaresProtocolVersion: declaresProtocolVersion,
        instructions: model.instructions,
        definitions: definitions,
      );

  return _ExportDocument(
    catalogId: model.catalogId,
    definitionClassName: model.definitionClassName,
    sourcePath: catalog.sourcePath,
    document: a2uiCatalog.toJson(),
  );
}

CatalogModel _readCatalogModel(_ResolvedCatalog catalog) {
  try {
    return PropsGenerator().readCatalogForTest(catalog.element);
  } on InvalidGenerationSourceError catch (error) {
    final String message = _formatInvalidGenerationError(
      catalog.definitionClassName,
      error,
    );
    throw CatalogJsonExportFailure(message, sourcePath: catalog.sourcePath);
  } on CatalogJsonExportFailure {
    rethrow;
  } catch (error) {
    throw CatalogJsonExportFailure(
      'Failed to export catalog "${catalog.definitionClassName}": $error',
      sourcePath: catalog.sourcePath,
    );
  }
}

String _formatInvalidGenerationError(
  String definitionClassName,
  InvalidGenerationSourceError error,
) {
  final String detail = error.message;
  // Preserve the generator's actionable message but make sure the definition
  // class name and offending detail are present.
  if (detail.contains(definitionClassName)) return detail;
  return 'Failed to export catalog "$definitionClassName": $detail';
}

void _mergeDefs(Map<String, Object?> target, Map<String, Object?>? source) {
  if (source == null) return;
  for (final MapEntry<String, Object?> entry in source.entries) {
    target.putIfAbsent(entry.key, () => entry.value);
  }
}

List<_PlannedWrite> _planWrites(
  List<_ExportDocument> documents,
  String outputDirectory, {
  void Function(String)? onWarning,
}) {
  final Map<String, int> usedNames = <String, int>{};
  final List<_PlannedWrite> planned = <_PlannedWrite>[];

  for (final _ExportDocument document in documents) {
    final String baseName = _snakeCase(document.definitionClassName);
    String fileName = '$baseName.json';
    if (usedNames.containsKey(fileName)) {
      final String suffix = _sanitizeIdSuffix(document.catalogId);
      final String disambiguated = suffix.isEmpty
          ? '${baseName}_${usedNames[fileName]}'
          : '${baseName}_$suffix';
      fileName = '$disambiguated.json';
      // Ensure uniqueness even after disambiguation.
      int counter = 2;
      while (usedNames.containsKey(fileName)) {
        fileName = '${disambiguated}_$counter.json';
        counter++;
      }
      onWarning?.call(
        'Catalog "${document.definitionClassName}" collides on output name '
        '"$baseName.json"; writing "$fileName" instead.',
      );
    }
    usedNames[fileName] = (usedNames[fileName] ?? 0) + 1;
    planned.add(
      _PlannedWrite(
        catalogId: document.catalogId,
        definitionClassName: document.definitionClassName,
        sourcePath: document.sourcePath,
        outputPath: p.join(outputDirectory, fileName),
        document: document.document,
      ),
    );
  }
  return planned;
}

String _snakeCase(String name) {
  final StringBuffer buffer = StringBuffer();
  for (int i = 0; i < name.length; i++) {
    final String char = name[i];
    final bool isUpper =
        char.toUpperCase() == char && char.toLowerCase() != char;
    final bool isDigit =
        char.codeUnitAt(0) >= 0x30 && char.codeUnitAt(0) <= 0x39;
    if (isUpper) {
      final bool prevIsLower =
          i > 0 &&
          name[i - 1].toLowerCase() == name[i - 1] &&
          name[i - 1].toUpperCase() != name[i - 1];
      final bool nextIsLower =
          i + 1 < name.length &&
          name[i + 1].toLowerCase() == name[i + 1] &&
          name[i + 1].toUpperCase() != name[i + 1];
      final bool prevIsDigit =
          i > 0 &&
          name[i - 1].codeUnitAt(0) >= 0x30 &&
          name[i - 1].codeUnitAt(0) <= 0x39;
      if (i > 0 &&
          (prevIsLower ||
              prevIsDigit ||
              (nextIsLower &&
                  buffer.isNotEmpty &&
                  !buffer.toString().endsWith('_')))) {
        // Add underscore before upper in camelCase or acronym boundary.
        if (!buffer.toString().endsWith('_')) buffer.write('_');
      }
      buffer.write(char.toLowerCase());
    } else if (isDigit) {
      final bool prevIsLetter =
          i > 0 && name[i - 1].toLowerCase() != name[i - 1].toUpperCase();
      if (i > 0 && prevIsLetter && !buffer.toString().endsWith('_')) {
        // no underscore by default, keep digits attached
      }
      buffer.write(char);
    } else if (char == '_' || char == '-' || char == ' ') {
      if (buffer.isNotEmpty && !buffer.toString().endsWith('_')) {
        buffer.write('_');
      }
    } else {
      buffer.write(char.toLowerCase());
    }
  }
  final String result = buffer.toString();
  return result.isEmpty ? 'catalog' : result;
}

String _sanitizeIdSuffix(String catalogId) {
  String value = catalogId;
  // Prefer a stable tail of URI-like ids.
  final Uri? uri = Uri.tryParse(value);
  if (uri != null) {
    final List<String> segments = uri.pathSegments
        .where((s) => s.isNotEmpty)
        .toList();
    if (segments.isNotEmpty) {
      // drop trailing catalog.json-ish file name
      final List<String> trimmed = List<String>.from(segments);
      if (trimmed.last.toLowerCase().endsWith('.json')) {
        trimmed.removeLast();
      }
      if (trimmed.isNotEmpty) {
        value = trimmed.join('_');
      } else {
        value = uri.host;
      }
    } else if (uri.host.isNotEmpty) {
      value = uri.host;
    }
  }
  value = value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_');
  value = value.replaceAll(RegExp(r'_+'), '_');
  value = value.replaceAll(RegExp(r'^_|_$'), '');
  return value;
}

String _encodeJson(Map<String, Object?> document, {required bool pretty}) {
  if (pretty) {
    return '${const JsonEncoder.withIndent('  ').convert(document)}\n';
  }
  return '${jsonEncode(document)}\n';
}

String? _dartSdkPath() {
  try {
    io.Directory dir = io.File(io.Platform.resolvedExecutable).parent;
    for (int i = 0; i < 8; i++) {
      final String version = p.join(dir.path, 'version');
      final String libDir = p.join(dir.path, 'lib');
      if (io.File(version).existsSync() &&
          io.Directory(libDir).existsSync() &&
          io.Directory(p.join(dir.path, 'bin')).existsSync()) {
        return dir.path;
      }
      final String candidate = p.join(dir.path, 'bin', 'cache', 'dart-sdk');
      if (io.File(p.join(candidate, 'version')).existsSync()) return candidate;
      final String inner = p.join(dir.path, 'cache', 'dart-sdk');
      if (io.File(p.join(inner, 'version')).existsSync()) return inner;
      dir = dir.parent;
    }
  } catch (_) {}
  return null;
}

bool _hasA2uiGenCatalogAnnotation(
  InterfaceElement klass,
  ResolvedUnitResult unit,
) {
  if (carriesA2uiMarker(klass, 'A2uiGenCatalog')) return true;
  for (final ElementAnnotation meta in klass.metadata.annotations) {
    final InterfaceElement? annotationClass = annotationClassOf(meta);
    if (annotationClass != null) {
      if (annotationClass.name == 'A2uiGenCatalog') {
        final String uri = annotationClass.library.uri.toString();
        if (uri.contains('a2uigen_annotation')) return true;
      }
      continue;
    }
    // Unresolved annotation: fall back to AST name.
    final String source = meta.toSource();
    if (source.startsWith('@A2uiGenCatalog')) return true;
  }
  return false;
}

void _normalizePackageConfig(String projectPath) {
  final io.File configFile = io.File(
    p.join(projectPath, '.dart_tool', 'package_config.json'),
  );
  if (!configFile.existsSync()) return;
  Map<String, Object?> decoded;
  try {
    decoded = jsonDecode(configFile.readAsStringSync()) as Map<String, Object?>;
  } catch (_) {
    return;
  }
  final Object? packagesRaw = decoded['packages'];
  if (packagesRaw is! List) return;

  final Map<String, String> ownRoots = _ownPackageRoots();
  bool changed = false;
  final List<Object?> packages = <Object?>[];
  for (final Object? item in packagesRaw) {
    if (item is! Map) {
      packages.add(item);
      continue;
    }
    final Map<String, Object?> entry = Map<String, Object?>.from(item);
    final String? name = entry['name'] as String?;
    final String? rootUri = entry['rootUri'] as String?;
    if (name != null && rootUri != null) {
      final String? absolute = _absolutizeRootUri(
        rootUri,
        configFile.parent.path,
      );
      if (absolute != null) {
        final String absPath = p.normalize(p.fromUri(Uri.parse(absolute)));
        if (!io.Directory(absPath).existsSync()) {
          final String? own = ownRoots[name];
          if (own != null) {
            entry['rootUri'] = own;
            changed = true;
          }
        } else if (absolute != rootUri) {
          entry['rootUri'] = absolute;
          changed = true;
        }
      } else {
        final String? own = ownRoots[name];
        if (own != null) {
          entry['rootUri'] = own;
          changed = true;
        }
      }
    }
    packages.add(entry);
  }
  if (!changed) return;
  decoded['packages'] = packages;
  configFile.writeAsStringSync(jsonEncode(decoded));
}

String? _absolutizeRootUri(String rootUri, String configDir) {
  try {
    final Uri uri = Uri.parse(rootUri);
    if (uri.scheme == 'file') {
      return uri.toString();
    }
    if (uri.hasScheme) return null;
    final Uri resolved = Uri.directory(configDir).resolveUri(uri);
    return resolved.toString();
  } catch (_) {
    return null;
  }
}

Map<String, String> _ownPackageRoots() {
  final List<String> candidates = <String>[
    p.join(io.Directory.current.path, '.dart_tool', 'package_config.json'),
    p.join(
      io.Directory.current.path,
      'packages',
      'a2uigen',
      '.dart_tool',
      'package_config.json',
    ),
  ];
  for (final String candidate in candidates) {
    final io.File file = io.File(candidate);
    if (!file.existsSync()) continue;
    try {
      final Map<String, Object?> decoded =
          jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
      final Object? packagesRaw = decoded['packages'];
      if (packagesRaw is! List) continue;
      final Map<String, String> roots = <String, String>{};
      for (final Object? item in packagesRaw) {
        if (item is! Map) continue;
        final String? name = item['name'] as String?;
        final String? rootUri = item['rootUri'] as String?;
        if (name == null || rootUri == null) continue;
        final String? absolute = _absolutizeRootUri(rootUri, file.parent.path);
        if (absolute != null) roots[name] = absolute;
      }
      if (roots.isNotEmpty) return roots;
    } catch (_) {}
  }
  return const <String, String>{};
}
