/// The single shared analyzer harness for the `a2uigen` generator tests.
///
/// This is the ONLY place in `test/**` that knows how to locate the Dart SDK
/// (for the analyzer's `sdkPath` and for the `dart` binary used to spawn the
/// catalog-export CLI). Every suite that needs a resolved library, a real
/// on-disk project, or a Dart executable goes through these primitives, so the
/// SDK-resolution logic exists exactly once.
///
/// ## Real-package resolution
///
/// The generator's canonical-URI checkers key on
/// `package:a2uigen_annotation/src/annotations.dart#<Marker>`, and the
/// classifier trusts `package:a2ui_core/`. A test fixture is therefore most
/// faithful when it resolves against the REAL installed packages rather than
/// hand-written stand-ins. [writeRealPackageProject] / [copyPackageConfig] make
/// that possible without a `pub get` and without network:
///
///   * the temp project holds the test sources under `lib/` of a host package,
///     so they register under `package:<host>/...` URIs;
///   * its `.dart_tool/package_config.json` is THIS package's own resolved
///     config with the `a2uigen` entry repointed at the temp root and RENAMED to
///     the host package — the temp root therefore has exactly ONE entry, because
///     `package_config` refuses a config that registers one directory as two
///     packages (see [copyPackageConfig] and [_assertValidPackageConfig]). Every
///     other entry (`a2uigen_annotation`, `a2ui_core`, `analyzer`, …) keeps
///     pointing at the real pub-cache / path packages this package resolves
///     against, with RELATIVE rootURIs (what `pub get` writes for a path
///     dependency) absolutized so they still resolve from the temp directory;
///   * [analysisContextCollection] then builds ONE [AnalysisContextCollection]
///     over that on-disk config (cached per project directory), and
///     [resolveProjectLibrary] reads a library through it.
///
/// The real packages this resolves against are `a2uigen_annotation` (the
/// annotation surface), `a2ui_core` (the SDK model), and — where the package
/// config lists it — `a2ui_cli`. The current `.dart_tool/package_config.json`
/// maps `a2ui_core` and `a2uigen_annotation` directly; `a2ui_cli` resolves
/// through the same copied-config mechanism whenever it is present in the
/// resolved config.
///
/// ## One collection per test file
///
/// [analysisContextCollection] memoizes a single collection per project
/// directory, and the suites create their fixture project inside `setUpAll`,
/// so an entire test file shares one resolved analysis context rather than
/// rebuilding it for every library read.
///
/// ## Can a fixture import `a2ui_flutter` (or anything else that reaches `dart:ui`)?
///
/// NO — and the answer is recorded here so the suite is not re-probed. The
/// analysis contexts this harness builds use [dartSdkPath], the Flutter SDK's
/// bundled STANDALONE Dart root (`<flutter>/bin/cache/dart-sdk`). Its `lib/` has
/// no `ui` directory: `dart:ui` is contributed only by the Flutter engine
/// (`<flutter>/bin/cache/pkg/sky_engine/lib/ui`), and no
/// [AnalysisContextCollection] here points `sdkPath` at `sky_engine`. So a
/// fixture source that does `import 'package:a2ui_flutter/a2ui_flutter.dart'`
/// pulls in `package:flutter/widgets.dart`, which transitively imports
/// `dart:ui`, and that import does not resolve in the harness — under
/// `flutter test` as well as under `dart test`. It does NOT break the rest of
/// the config (an unresolvable import degrades that one library; it does not
/// drop the project's packages), but the fixture's `Widget` / `BuildContext`
/// types would read as unresolved, so fixtures declare their own plain shells
/// (see `catalog_export_fixture.dart`'s `kExportSdkShells`) and never import
/// `package:a2ui_flutter/`.
///
/// Separately: the suites import `package:flutter_test`, so they run under
/// `flutter test`, not `dart test`.
library;

import 'dart:convert';
import 'dart:io' as io;

import 'package:analyzer/dart/analysis/analysis_context.dart';
import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/file_system/physical_file_system.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// The Dart SDK root the analyzer reads. Under `flutter test` the resolved
/// executable is the engine's `flutter_tester`, so walk up to the directory
/// containing `bin/cache/dart-sdk`.
///
/// This is the only SDK-locator in the test tree.
String dartSdkPath() {
  io.Directory dir = io.File(io.Platform.resolvedExecutable).parent;
  for (int i = 0; i < 8; i++) {
    final String candidate = '${dir.path}/bin/cache/dart-sdk';
    if (io.File('$candidate/version').existsSync()) return candidate;
    dir = dir.parent;
  }
  throw StateError(
    'cannot locate a Dart SDK from ${io.Platform.resolvedExecutable}',
  );
}

/// The Dart `dart` executable, for spawning the catalog-export CLI.
///
/// Under `flutter test` [io.Platform.resolvedExecutable] is the
/// `flutter_tester`, not `dart`, so spawning it as `dart run …` misbehaves.
/// Derive the `dart` binary by walking up from the running executable to a
/// sibling `dart-sdk/bin/dart` (works for Flutter SDK layouts on any platform).
/// Falls back to [io.Platform.resolvedExecutable] when it is already `dart`, or
/// to `dart` on PATH as a last resort.
///
/// This is the only `dart`-binary locator in the test tree.
String dartExecutable() {
  final String resolved = io.Platform.resolvedExecutable;
  final String name = io.File(resolved).uri.pathSegments.last;
  final bool isWindows = io.Platform.isWindows;
  final String dartName = isWindows ? 'dart.exe' : 'dart';
  final String testerName = isWindows ? 'flutter_tester.exe' : 'flutter_tester';
  if (name == dartName) return resolved;
  if (name == testerName) {
    io.Directory dir = io.File(resolved).parent;
    for (int i = 0; i < 8; i++) {
      final io.File candidate = io.File(
        '${dir.path}${io.Platform.pathSeparator}dart-sdk'
        '${io.Platform.pathSeparator}bin'
        '${io.Platform.pathSeparator}$dartName',
      );
      if (candidate.existsSync()) return candidate.absolute.path;
      final io.Directory parent = dir.parent;
      if (parent.path == dir.path) break;
      dir = parent;
    }
  }
  return dartName;
}

/// Copies THIS package's resolved `.dart_tool/package_config.json` into
/// [projectRoot]/.dart_tool/, repointing the entry named [rewritePackageName]
/// at [rewriteRootUri] (as a `file://` URI with `packageUri: lib/`).
///
/// This is how a fixture gets the REAL `a2uigen_annotation` / `a2ui_core` /
/// `a2ui_cli` packages without a `pub get`: this package is already resolved,
/// so its config lists every dependency at its real on-disk root.
///
/// Every RELATIVE `rootUri` in the source config (path dependencies are written
/// relative to `.dart_tool/`; `pub get` emits `../../a2uigen_annotation` for the
/// sibling `a2uigen_annotation` package) is ABSOLUTIZED against the source
/// config's own directory before being written. A copied config would otherwise
/// resolve those packages relative to the TEMP project — `package:a2uigen_annotation`
/// → `<systemTemp>/a2uigen_annotation`, which does not exist — and the fixture's
/// annotations would resolve to nothing, so no canonical-URI checker would match.
/// (The catalog exporter repairs a copied config the same way, see its
/// `_normalizePackageConfig`, but a plain `AnalysisContextCollection` over the
/// project — [analysisContextCollection] — does not, so the config written here
/// must be correct on disk.)
///
/// When [addPackageName] is given, the repointed entry is additionally RENAMED
/// to it: [projectRoot] then registers under the fixture's own host package name
/// (`package:my_app/host_codecs.dart` resolves across the fixture's libraries)
/// and the temp root keeps exactly ONE entry. A config must not register one
/// directory as two packages — [_assertValidPackageConfig] says why.
void copyPackageConfig({
  required String projectRoot,
  required String rewritePackageName,
  required String rewriteRootUri,
  String? addPackageName,
}) {
  final io.File ownConfig = io.File('.dart_tool/package_config.json');
  if (!ownConfig.existsSync()) {
    throw StateError(
      'the a2uigen package itself is not resolved: no '
      '.dart_tool/package_config.json relative to ${io.Directory.current.path}',
    );
  }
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
      // Relative to THIS config's directory: make it absolute so it survives
      // the copy to another place on disk.
      entry['rootUri'] = configBase.resolve(rootUri).toString();
    }
    if (entry['name'] != rewritePackageName) {
      packages[i] = entry;
      continue;
    }
    entry['rootUri'] = _fileUri(rewriteRootUri);
    entry['packageUri'] = 'lib/';
    // The host package the fixture sources belong to: `pub get` registers a
    // project under its own pubspec name, and a multi-file fixture imports
    // across its libraries (`package:my_app/host_codecs.dart`), so the repointed
    // entry is RENAMED to that host name instead of a second entry being
    // appended for the same directory. One root directory, one package: see
    // [_assertValidPackageConfig].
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

/// Rejects a generated config that `package_config` would refuse.
///
/// The check is not defensive padding: `parsePackageConfigJsonFile` (analyzer
/// 14.7.0, `src/context/packages.dart`) wraps `PackageConfig.parseString` in
/// `try { … } catch (e) { return Packages.empty; }`, and that parse THROWS for a
/// config with a duplicate package name or with two packages sharing one root
/// directory (`SimplePackageConfig._validatePackages` →
/// `ConflictType.sameRoots`). The analyzer then reports no packages at all, so
/// EVERY `package:` import in the project resolves to null — silently. A temp
/// project built that way shows up far away from here, as "the library declares
/// no @A2uiGenComponent class for X" or "A2uiCodec is not visible from the
/// host". Catching it here names the offending entries instead.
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

/// The identity of a package root as `package_config` compares it: the root URI
/// with exactly one trailing `/` (`package_config_json.dart` resolves `rootUri`
/// against the config's directory and then normalizes a root path that does not
/// end in `/` by appending one).
String _rootKey(String rootUri) {
  final String withoutFragment = rootUri.split('#').first;
  return withoutFragment.endsWith('/') ? withoutFragment : '$withoutFragment/';
}

/// Creates a temp real-package project directory holding [sources]
/// (project-relative path → contents, e.g. `'lib/table_catalog.dart'`), a
/// minimal `pubspec.yaml` for the host package named [name], and a
/// `package_config.json` copied from THIS package with the `a2uigen` entry
/// repointed at the temp root AND renamed to [name], so the sources resolve as
/// `package:<name>/…` while every other entry keeps its real on-disk root (see
/// the library doc comment and [copyPackageConfig]).
///
/// When [withPackageConfig] is false the copied config is removed again — the
/// missing-package-config error case.
///
/// The directory is deleted in `addTearDown`, so call this from a test body or
/// `setUp` / `setUpAll`.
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
  // The temp root is registered ONCE, under the host name: `pub get` would write
  // the project's own entry as `name: my_app`, and the fixture sources import
  // across their own libraries by that URI (`package:my_app/host_codecs.dart`).
  // Nothing here registers the temp root a second time under `a2uigen` — a
  // package_config with two packages for one root directory is rejected, and the
  // analyzer then sees no packages at all (see [_assertValidPackageConfig]).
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

/// The on-disk `package:` URI a source at [relativePath] under a host package
/// named [name] is registered to (e.g. `package:my_app/table_catalog.dart`).
String packageUriFor(String name, String relativePath) {
  final String withoutLib = relativePath.startsWith('lib/')
      ? relativePath.substring('lib/'.length)
      : relativePath;
  return 'package:$name/$withoutLib';
}

// One AnalysisContextCollection per resolved project directory: the suites
// create their project in setUpAll and share the single context across every
// library read in the file.
final Map<String, AnalysisContextCollection> _collections =
    <String, AnalysisContextCollection>{};

/// The [AnalysisContextCollection] over the on-disk real-package project at
/// [projectDirectory], created with [dartSdkPath] and the physical file system.
///
/// Memoized per normalized project directory, so one test file (one fixture
/// project) reuses a single collection rather than rebuilding it per call.
AnalysisContextCollection analysisContextCollection(String projectDirectory) {
  final String projectPath = p.normalize(p.absolute(projectDirectory));
  return _collections.putIfAbsent(
    projectPath,
    () => AnalysisContextCollection(
      includedPaths: <String>[projectPath],
      resourceProvider: PhysicalResourceProvider.INSTANCE,
      sdkPath: dartSdkPath(),
    ),
  );
}

/// Resolves [relativePath] inside the real-package project at
/// [projectDirectory] through [analysisContextCollection] — so the REAL
/// `package:a2uigen_annotation` / `package:a2ui_core` declarations back the
/// annotations — and returns its [LibraryElement].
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
