library;

import 'dart:convert';
import 'dart:io' as io;

import 'package:analyzer/dart/analysis/analysis_context.dart';
import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/file_system/physical_file_system.dart';
import 'package:test/test.dart';
import 'package:path/path.dart' as p;

String dartSdkPath() {
  io.Directory dir = io.File(io.Platform.resolvedExecutable).parent;
  for (int i = 0; i < 8; i++) {
    if (io.File('${dir.path}/version').existsSync() &&
        io.Directory('${dir.path}/lib').existsSync()) {
      return dir.path;
    }
    dir = dir.parent;
  }
  throw StateError(
    'cannot locate a Dart SDK from ${io.Platform.resolvedExecutable}',
  );
}

String dartExecutable() => io.Platform.resolvedExecutable;

io.File _findOwnPackageConfig() {
  io.Directory dir = io.Directory.current;
  for (int i = 0; i < 8; i++) {
    final io.File candidate = io.File(
      p.join(dir.path, '.dart_tool', 'package_config.json'),
    );
    if (candidate.existsSync()) return candidate;
    final io.Directory parent = dir.parent;
    if (parent.path == dir.path) break;
    dir = parent;
  }
  throw StateError(
    'the a2uigen package itself is not resolved: no '
    '.dart_tool/package_config.json found from ${io.Directory.current.path} upward',
  );
}

void copyPackageConfig({
  required String projectRoot,
  required String rewritePackageName,
  required String rewriteRootUri,
  String? addPackageName,
}) {
  final io.File ownConfig = _findOwnPackageConfig();
  final Uri configBase = ownConfig.absolute.uri;
  final Map<String, Object?> decoded =
      jsonDecode(ownConfig.readAsStringSync())! as Map<String, Object?>;
  final List<Object?> packages = (decoded['packages']! as List<Object?>)
      .toList();
  bool rewrote = false;
  for (int i = 0; i < packages.length; i++) {
    final Map<String, Object?> entry = Map<String, Object?>.from(
      packages[i]! as Map,
    );
    final String rootUri = entry['rootUri']! as String;
    if (!rootUri.contains(':')) {
      entry['rootUri'] = configBase.resolve(rootUri).toString();
    }
    if (entry['name'] != rewritePackageName) {
      packages[i] = entry;
      continue;
    }
    entry['rootUri'] = _fileUri(rewriteRootUri);
    entry['packageUri'] = 'lib/';

    if (addPackageName != null) {
      entry['name'] = addPackageName;
    }
    packages[i] = entry;
    rewrote = true;
  }
  if (!rewrote) {
    throw StateError(
      'the copied package_config.json declares no "$rewritePackageName" entry',
    );
  }
  _assertValidPackageConfig(packages);
  io.Directory('$projectRoot/.dart_tool').createSync(recursive: true);
  io.File('$projectRoot/.dart_tool/package_config.json').writeAsStringSync(
    jsonEncode(<String, Object?>{'configVersion': 2, 'packages': packages}),
  );
}

void _assertValidPackageConfig(List<Object?> packages) {
  final Set<String> names = <String>{};
  final Map<String, String> nameByRoot = <String, String>{};
  for (final Object? item in packages) {
    final Map<String, Object?> entry = item! as Map<String, Object?>;
    final String name = entry['name']! as String;
    final String rootUri = entry['rootUri']! as String;
    if (!names.add(name)) {
      throw StateError(
        'package_config.json would declare the package "$name" twice',
      );
    }
    final String key = _rootKey(rootUri);
    final String? owner = nameByRoot[key];
    if (owner != null) {
      throw StateError(
        'package_config.json would register the same root directory for the '
        'packages "$owner" and "$name" ($rootUri); package_config rejects such '
        'a config and the analyzer then resolves no packages at all, so every '
        'package: import in the project silently fails',
      );
    }
    nameByRoot[key] = name;
  }
}

String _rootKey(String rootUri) {
  final String withoutFragment = rootUri.split('#').first;
  return withoutFragment.endsWith('/') ? withoutFragment : '$withoutFragment/';
}

io.Directory writeRealPackageProject(
  Map<String, String> sources, {
  String name = 'my_app',
  bool withPackageConfig = true,
}) {
  final io.Directory temp = io.Directory.systemTemp.createTempSync(
    'a2ui_harness_project_',
  );
  addTearDown(() => temp.deleteSync(recursive: true));
  sources.forEach((String relative, String source) {
    final io.File file = io.File('${temp.path}/$relative')
      ..createSync(recursive: true)
      ..writeAsStringSync(source);
    assert(file.existsSync());
  });
  io.File('${temp.path}/pubspec.yaml').writeAsStringSync('''
name: $name
environment:
  sdk: ^3.14.0
dependencies:
  a2uigen_annotation: any
  a2ui_core: any
  a2uigen: any
''');

  copyPackageConfig(
    projectRoot: temp.path,
    rewritePackageName: 'a2uigen',
    rewriteRootUri: temp.path,
    addPackageName: name,
  );
  if (!withPackageConfig) {
    io.File('${temp.path}/.dart_tool/package_config.json').deleteSync();
  }
  return temp;
}

String packageUriFor(String name, String relativePath) {
  final String withoutLib = relativePath.startsWith('lib/')
      ? relativePath.substring('lib/'.length)
      : relativePath;
  return 'package:$name/$withoutLib';
}

final Map<String, AnalysisContextCollection> _collections =
    <String, AnalysisContextCollection>{};

AnalysisContextCollection analysisContextCollection(String projectDirectory) {
  final String projectPath = p.normalize(p.absolute(projectDirectory));
  final AnalysisContextCollection? cached = _collections.remove(projectPath);
  if (cached != null) {
    _collections[projectPath] = cached;
    return cached;
  }
  // Keep the cache small to avoid holding many analysis contexts (and their
  // file watchers) alive across large test suites, which can surface as
  // spurious IO failures.
  const int maxCachedContexts = 4;
  while (_collections.length >= maxCachedContexts) {
    _collections.remove(_collections.keys.first);
  }
  final AnalysisContextCollection created = AnalysisContextCollection(
    includedPaths: <String>[projectPath],
    resourceProvider: PhysicalResourceProvider.INSTANCE,
    sdkPath: dartSdkPath(),
  );
  _collections[projectPath] = created;
  return created;
}

Future<LibraryElement> resolveProjectLibrary(
  String projectDirectory,
  String relativePath,
) async {
  final String projectPath = p.normalize(p.absolute(projectDirectory));
  final String filePath = p.normalize(p.join(projectPath, relativePath));
  final AnalysisContext context = analysisContextCollection(projectPath)
      .contextFor(filePath);
  final SomeResolvedLibraryResult result = await context.currentSession
      .getResolvedLibrary(filePath);
  if (result is! ResolvedLibraryResult) {
    throw StateError('resolving $relativePath produced ${result.runtimeType}');
  }
  return result.element;
}

String _fileUri(String path) {
  final String absolute = io.File(path).absolute.path;
  final String normalized = absolute.replaceAll(r'\', '/');
  return normalized.startsWith('/')
      ? 'file://$normalized'
      : 'file:///$normalized';
}
