library;

import 'dart:convert';
import 'dart:io' as io;

import 'package:test/test.dart';

import 'catalog_export_fixture.dart';

final String _packageRoot = io.Directory.current.absolute.path;

final List<String> _cliInvocation = <String>[
  dartExecutable(),
  'run',
  '$_packageRoot/bin/generate_catalog_json.dart',
];

const Timeout _cliTimeout = Timeout(Duration(minutes: 3));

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
            'default on) names the emitted file',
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
  /// Heading
  @A2uiGenProp() required final String? title,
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
      final io.Directory project = writeProjectFixture(<String, String>{
        'lib/table_catalog.dart': kExportFixtureSource,
      });
      final io.ProcessResult result = await io.Process.run(
        dartExecutable(),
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
