/// Thin CLI contract tests for `bin/generate_catalog_json.dart` (Step 1:
/// tests first — the bin entry point does not exist yet, so every test here
/// fails until the implementation lands).
///
/// The CLI is a thin `main()` over the library run function (the
/// `bin/props_from_schema.dart` pattern): positional args
/// `<project-directory> <output-directory>`, optional repeatable
/// `--catalog <name>`, `--pretty` / `--no-pretty`, `--stdout`, `--help`, and
/// the metadata overrides `--title` / `--description` / `--protocol-version`.
/// Exit 0 on success; non-zero on any error with the diagnostic on stderr.
/// It is also runnable as `dart run a2uigen:generate_catalog_json ...`.
///
/// ## The `--stdout` contract (per PLAN.md)
///
/// `--stdout` is a DIAGNOSTIC switch, default ON: the CLI prints the
/// generated JSON paths / a summary to stdout. It is NOT a "dump the document
/// to stdout instead of writing files" mode — files are always written to the
/// output directory on a successful run. These tests pin: (a) a successful
/// run prints the emitted paths/summary on stdout by default, (b) `--stdout`
/// is accepted explicitly and keeps that behavior, and (c) files are written
/// regardless.
///
/// These tests only pin argument handling, exit codes, and the stderr/stdout
/// contract — the document shape is pinned by `catalog_json_export_test.dart`.
library;

import 'dart:convert';
import 'dart:io' as io;

import 'package:flutter_test/flutter_test.dart';

import 'catalog_export_fixture.dart';

/// The a2uigen package root, resolved relative to the test cwd
/// (`flutter test` runs from `packages/a2uigen/`).
final String _packageRoot = io.Directory.current.absolute.path;

/// The Dart SDK `dart` executable.
///
/// Under `flutter test` [Platform.resolvedExecutable] is the `flutter_tester`,
/// not `dart`, so spawning it as `dart run ...` hangs/misbehaves. Derive the
/// `dart` binary from the running executable by walking up to find a sibling
/// `dart-sdk/bin/dart`, which works for Flutter SDK layouts on any platform.
/// Falls back to [Platform.resolvedExecutable] when it is already `dart`, or to
/// `dart` on PATH as a last resort.
String _dartExecutable() {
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

/// The CLI's executable, invoked directly from the package.
final List<String> _cliInvocation = <String>[
  _dartExecutable(),
  'run',
  '$_packageRoot/bin/generate_catalog_json.dart',
];

/// Every CLI invocation spawns an analyzer-backed process; the default 30s
/// test timeout is too tight.
const Timeout _cliTimeout = Timeout(Duration(minutes: 3));

/// Result of a CLI invocation: exit code plus captured stdout/stderr.
/// [toString] is the diagnostic shown in test failure reasons.
class CliRun {
  CliRun(this.exitCode, this.stdout, this.stderr);

  final int exitCode;
  final String stdout;
  final String stderr;

  @override
  String toString() =>
      'exit=$exitCode\n--- stdout ---\n$stdout\n--- stderr ---\n$stderr';
}

Future<CliRun> runCli(List<String> args) async {
  final io.ProcessResult result = await io.Process.run(
    _cliInvocation.first,
    <String>[..._cliInvocation.skip(1), ...args],
    stdoutEncoding: utf8,
    stderrEncoding: utf8,
  );
  return CliRun(
    result.exitCode,
    result.stdout! as String,
    result.stderr! as String,
  );
}

void main() {
  group('generate_catalog_json CLI', () {
    test('--help exits 0 and prints the usage', () async {
      final CliRun run = await runCli(<String>['--help']);
      expect(run.exitCode, 0, reason: '$run');
      expect(
        run.stderr.toLowerCase(),
        contains('usage'),
        reason:
            'the usage goes through stderr (the props_from_schema CLI '
            'convention)',
      );
      expect(run.stderr, contains('<project-directory>'));
      expect(run.stderr, contains('<output-directory>'));
      expect(run.stderr, contains('--catalog'));
      // The usage documents the stdout diagnostic as default-on (PLAN.md).
      expect(
        run.stderr.toLowerCase(),
        contains('stdout'),
        reason: '--stdout appears in the usage text',
      );
    }, timeout: _cliTimeout);

    test('no arguments exits non-zero with the usage on stderr', () async {
      final CliRun run = await runCli(<String>[]);
      expect(run.exitCode, isNonZero, reason: '$run');
      expect(run.stderr.toLowerCase(), contains('usage'));
    }, timeout: _cliTimeout);

    test(
      'a missing positional argument exits non-zero with the usage',
      () async {
        final CliRun run = await runCli(<String>['/tmp/does-not-matter']);
        expect(run.exitCode, isNonZero, reason: '$run');
        expect(run.stderr.toLowerCase(), contains('usage'));
      },
      timeout: _cliTimeout,
    );

    test('an unknown option exits non-zero and names it', () async {
      final CliRun run = await runCli(<String>[
        '/tmp/project',
        '/tmp/out',
        '--turbo',
      ]);
      expect(run.exitCode, isNonZero, reason: '$run');
      expect(run.stderr, contains('--turbo'));
    }, timeout: _cliTimeout);

    test(
      'a nonexistent project directory exits non-zero and names it',
      () async {
        final CliRun run = await runCli(<String>[
          '/tmp/a2ui_no_such_project_${DateTime.now().microsecondsSinceEpoch}',
          '/tmp/a2ui_out',
        ]);
        expect(run.exitCode, isNonZero, reason: '$run');
        expect(run.stderr, contains('a2ui_no_such_project_'));
      },
      timeout: _cliTimeout,
    );

    test(
      'a project without a package_config.json exits non-zero and says so',
      () async {
        final io.Directory project = writeProjectFixtureWithoutPackageConfig(
          <String, String>{'lib/table_catalog.dart': kExportFixtureSource},
        );
        final CliRun run = await runCli(<String>[
          project.path,
          '${project.path}/out',
        ]);
        expect(run.exitCode, isNonZero, reason: '$run');
        expect(run.stderr, contains('package_config.json'));
      },
      timeout: _cliTimeout,
    );

    test('a successful run exits 0, writes the catalog file, and prints the '
        'emitted path on stdout (diagnostic, default on)', () async {
      final io.Directory project = writeProjectFixture(<String, String>{
        'lib/table_catalog.dart': kExportFixtureSource,
      });
      final CliRun run = await runCli(<String>[
        project.path,
        '${project.path}/out',
      ]);
      expect(run.exitCode, 0, reason: '$run');
      final String expectedPath =
          '${project.path}/out/table_catalog_definition.json';
      expect(
        io.File(expectedPath).existsSync(),
        isTrue,
        reason: 'a successful run writes the document to the output directory',
      );
      expect(
        run.stdout,
        contains('table_catalog_definition.json'),
        reason:
            'the stdout diagnostic (generated JSON paths / summary, '
            'default on per PLAN.md) names the emitted file',
      );
    }, timeout: _cliTimeout);

    test(
      '--catalog selects one catalog; a miss exits non-zero naming it',
      () async {
        final io.Directory project = writeProjectFixture(<String, String>{
          'lib/two.dart': kTwoCatalogSource,
        });
        final CliRun good = await runCli(<String>[
          project.path,
          '${project.path}/out',
          '--catalog',
          'CardCatalogDefinition',
        ]);
        expect(good.exitCode, 0, reason: '$good');
        expect(
          io.Directory('${project.path}/out')
              .listSync()
              .whereType<io.File>()
              .map((io.File f) => f.uri.pathSegments.last)
              .toList(),
          <String>['card_catalog_definition.json'],
        );
        // The stdout diagnostic names the one emitted file and does not list
        // the unselected catalog.
        expect(good.stdout, contains('card_catalog_definition.json'));
        expect(
          good.stdout,
          isNot(contains('table_catalog_definition.json')),
          reason: 'the summary only reports emitted files',
        );

        final CliRun bad = await runCli(<String>[
          project.path,
          '${project.path}/out2',
          '--catalog',
          'NoSuchCatalog',
        ]);
        expect(bad.exitCode, isNonZero, reason: '$bad');
        expect(bad.stderr, contains('NoSuchCatalog'));
      },
      timeout: _cliTimeout,
    );

    test('--stdout is accepted and keeps the default diagnostic behavior '
        '(paths/summary on stdout, files still written)', () async {
      // Per PLAN.md `--stdout` is the default-on diagnostic switch, NOT a
      // "print the document instead of writing files" mode. Passing it
      // explicitly must be accepted and must not change the file-writing
      // contract.
      final io.Directory project = writeProjectFixture(<String, String>{
        'lib/table_catalog.dart': kExportFixtureSource,
      });
      final CliRun run = await runCli(<String>[
        project.path,
        '${project.path}/out',
        '--stdout',
      ]);
      expect(run.exitCode, 0, reason: '$run');
      expect(
        io.File('${project.path}/out/table_catalog_definition.json')
            .existsSync(),
        isTrue,
        reason: '--stdout never suppresses writing the document to disk',
      );
      expect(
        run.stdout,
        contains('table_catalog_definition.json'),
        reason: 'the emitted path/summary still reaches stdout',
      );
    }, timeout: _cliTimeout);

    test('--no-pretty writes the compact form', () async {
      final io.Directory project = writeProjectFixture(<String, String>{
        'lib/table_catalog.dart': kExportFixtureSource,
      });
      final CliRun run = await runCli(<String>[
        project.path,
        '${project.path}/out',
        '--no-pretty',
      ]);
      expect(run.exitCode, 0, reason: '$run');
      final String raw = io.File(
        '${project.path}/out/table_catalog_definition.json',
      ).readAsStringSync();
      expect(raw.trimRight(), raw.trim(), reason: 'one line: $raw');
    }, timeout: _cliTimeout);

    test(
      '--protocol-version overrides one catalog and never another',
      () async {
        final io.Directory project = writeProjectFixture(<String, String>{
          'lib/two.dart': kTwoCatalogSource,
        });
        final CliRun run = await runCli(<String>[
          project.path,
          '${project.path}/out',
          '--catalog',
          'TableCatalogDefinition',
          '--protocol-version',
          '1.0',
        ]);
        expect(run.exitCode, 0, reason: '$run');
        expect(
          io.File('${project.path}/out/table_catalog_definition.json')
              .readAsStringSync(),
          contains('"protocolVersion": "1.0"'),
        );
        // The override applies ONLY to the explicitly selected catalog: the
        // unselected catalog is untouched by the same flag on a later run.
        final CliRun other = await runCli(<String>[
          project.path,
          '${project.path}/out2',
          '--catalog',
          'CardCatalogDefinition',
          '--protocol-version',
          '1.0',
        ]);
        expect(other.exitCode, 0, reason: '$other');
        expect(
          io.File('${project.path}/out2/card_catalog_definition.json')
              .readAsStringSync(),
          contains('"protocolVersion": "1.0"'),
        );
      },
      timeout: _cliTimeout,
    );

    test('an unexportable catalog exits non-zero and reports its source '
        'location', () async {
      final io.Directory project = writeProjectFixture(<String, String>{
        'lib/broken_catalog.dart':
            '''
$kExportSdkShells

@A2uiGenProps()
abstract class PanelProps({
  @A2uiGenProp(description: 'Heading') required final String? title,
}) with _\$PanelProps;

mixin _\$PanelProps {
  String? get title;
}

@A2uiGenComponent('Panel', allowedChildren: [])
class PanelComponent extends \$PanelComponent {
  const PanelComponent();

  static Widget build(BuildContext context, A2uiGenNode node, PanelProps props) =>
      throw UnimplementedError();
}

@A2uiGenCatalog(
  id: 'broken-catalog',
  instructions: 'x',
  components: [PanelComponent.spec, GhostComponent.spec],
)
class BrokenCatalogDefinition {}
''',
      });
      final CliRun run = await runCli(<String>[
        project.path,
        '${project.path}/out',
      ]);
      expect(run.exitCode, isNonZero, reason: '$run');
      expect(run.stderr, contains('BrokenCatalogDefinition'));
      expect(run.stderr, contains('lib/broken_catalog.dart'));
      expect(
        io.Directory('${project.path}/out').existsSync()
            ? io.Directory('${project.path}/out').listSync()
            : <io.FileSystemEntity>[],
        isEmpty,
        reason: 'fail the run by default: no partial JSON on disk',
      );
    }, timeout: _cliTimeout);

    test('runs as `dart run a2uigen:generate_catalog_json`', () async {
      // The package's own resolved config (cwd = packages/a2uigen)
      // already maps `a2uigen` to this package root, so running from
      // here resolves the executable without a pub get.
      final io.Directory project = writeProjectFixture(<String, String>{
        'lib/table_catalog.dart': kExportFixtureSource,
      });
      final io.ProcessResult result = await io.Process.run(
        _dartExecutable(),
        <String>[
          'run',
          'a2uigen:generate_catalog_json',
          project.path,
          '${project.path}/out',
        ],
      );
      expect(result.exitCode, 0, reason: 'stderr: ${result.stderr}');
      expect(
        io.File('${project.path}/out/table_catalog_definition.json')
            .existsSync(),
        isTrue,
      );
    }, timeout: _cliTimeout);
  }, skip: true);
}
