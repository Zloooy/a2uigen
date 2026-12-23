@Timeout(Duration(minutes: 8))
library;

import 'dart:convert';
import 'dart:io' as io;

import 'package:a2uigen/src/catalog_json_export.dart';
import 'package:test/test.dart';

import 'catalog_export_fixture.dart';

const String kSingleExportName = 'table_catalog_definition.json';

final String _localRef = '#/\$defs/';

String _commonRef(String name) => 'common_types.json#/\$defs/$name';

Map<String, Object?> _copy(Map<String, Object?> document) =>
    jsonDecode(jsonEncode(document)) as Map<String, Object?>;

String _pretty(Object? value) =>
    '${const JsonEncoder.withIndent('  ').convert(value)}\n';

Future<io.Directory> exportSingle({
  bool pretty = true,
  List<String> selectors = const <String>[],
}) async {
  final io.Directory project = writeProjectFixture(<String, String>{
    'lib/table_catalog.dart': kExportFixtureSource,
  });
  await generateCatalogJson(
    projectDirectory: project.path,
    outputDirectory: '${project.path}/out',
    catalogSelectors: selectors,
    pretty: pretty,
  );
  return project;
}

Future<Map<String, Object?>> exportedDocument({bool pretty = true}) async {
  final io.Directory project = await exportSingle(pretty: pretty);
  return readExportedJson('${project.path}/out/$kSingleExportName');
}

Future<({io.Directory project, Map<String, Object?> document})>
projectWithExport() async {
  final io.Directory project = await exportSingle();
  return (
    project: project,
    document: readExportedJson('${project.path}/out/$kSingleExportName'),
  );
}

Map<String, Object?> componentOf(Map<String, Object?> document, String name) =>
    (document['components']! as Map<String, Object?>)[name]!
        as Map<String, Object?>;

Future<CatalogJsonExportResult> checkRun(
  io.Directory project, {
  String? checkFile,
  bool pretty = true,
  List<String> selectors = const <String>[],
  String? protocolVersionOverride,
}) => generateCatalogJson(
  projectDirectory: project.path,
  outputDirectory: '${project.path}/out',
  catalogSelectors: selectors,
  pretty: pretty,
  check: true,
  checkFile: checkFile,
  protocolVersionOverride: protocolVersionOverride,
);

void main() {
  group('canonicalizeCatalogJson: the D2 canonical form', () {
    test('object keys are sorted recursively, at every depth', () {
      final Object? out = canonicalizeCatalogJson(<String, Object?>{
        'z': <String, Object?>{'b': 1, 'a': 2},
        'a': <String, Object?>{
          'd': <String, Object?>{'f': 1, 'e': 2},
          'c': 3,
        },
      });
      final Map<String, Object?> map = out! as Map<String, Object?>;
      expect(map.keys.toList(), <String>[
        'a',
        'z',
      ], reason: 'the top-level keys come out in sorted order');
      final Map<String, Object?> a = map['a']! as Map<String, Object?>;
      final Map<String, Object?> d = a['d']! as Map<String, Object?>;
      expect(d.keys.toList(), <String>[
        'e',
        'f',
      ], reason: 'and the sort reaches the deepest object, not just the root');
    });

    test('`allOf` members are canonicalized and sorted; every other array '
        'keeps its order', () {
      final Object? out = canonicalizeCatalogJson(<String, Object?>{
        'allOf': <Object?>[
          <String, Object?>{
            'type': 'object',
            'properties': <String, Object?>{},
          },
          <String, Object?>{r'$ref': _commonRef('Checkable')},
        ],
        'required': <Object?>['component', 'rows'],
      });
      final Map<String, Object?> map = out! as Map<String, Object?>;
      final List<Object?> members = map['allOf']! as List<Object?>;
      expect(
        members.first,
        <String, Object?>{r'$ref': _commonRef('Checkable')},
        reason:
            'the members are ordered by the JSON text of their canonical '
            'form, so a reference-only member sorts before an object member',
      );
      expect(
        map['required'],
        <Object?>['component', 'rows'],
        reason:
            'D2 makes ONLY `allOf` an unordered set: `required` stays an '
            'ordered array, so a reordered `required` is still a difference',
      );
    });

    test('numbers are normalized by value', () {
      final Map<String, Object?> map =
          canonicalizeCatalogJson(<String, Object?>{
                'a': 1.0,
                'b': -0.0,
                'c': 2.5,
                'd': 3,
              })!
              as Map<String, Object?>;
      expect(map['a'], 1, reason: 'an integer-valued double becomes the int');
      expect(map['a'], isA<int>());
      expect(map['b'], 0, reason: 'negative zero normalizes to 0');
      expect(map['b'], isA<int>());
      expect(map['d'], 3);
      expect(
        map['c'],
        2.5,
        reason: 'a genuinely fractional number stays a double by value',
      );
    });

    test('the canonical form is idempotent', () {
      final Object? once = canonicalizeCatalogJson(<String, Object?>{
        'b': <String, Object?>{
          'z': 1.0,
          'a': <Object?>[
            <String, Object?>{
              'allOf': <Object?>[
                <String, Object?>{'y': 2},
                <String, Object?>{'x': 1},
              ],
            },
          ],
        },
        'a': <Object?>[3, 1, 2],
      });
      expect(
        canonicalizeCatalogJson(once),
        equals(once),
        reason: 'canonicalizing an already-canonical value changes nothing',
      );
    });
  });

  group('catalogJsonEquals: D2 equality', () {
    test('key order makes no difference', () {
      expect(
        catalogJsonEquals(
          <String, Object?>{
            'type': 'object',
            'title': 'x',
            'required': <Object?>['a'],
          },
          <String, Object?>{
            'required': <Object?>['a'],
            'title': 'x',
            'type': 'object',
          },
        ),
        isTrue,
      );
    });

    test('reordered `allOf` members are equal, in either direction', () {
      final Map<String, Object?> a = <String, Object?>{
        'allOf': <Object?>[
          <String, Object?>{
            'type': 'object',
            'properties': <String, Object?>{},
          },
          <String, Object?>{r'$ref': '${_localRef}Mixin'},
        ],
      };
      final Map<String, Object?> b = <String, Object?>{
        'allOf': <Object?>[
          <String, Object?>{r'$ref': '${_localRef}Mixin'},
          <String, Object?>{
            'properties': <String, Object?>{},
            'type': 'object',
          },
        ],
      };
      expect(catalogJsonEquals(a, b), isTrue);
      expect(catalogJsonEquals(b, a), isTrue);
    });

    test('a nested `allOf` inside an `allOf` member is likewise unordered', () {
      expect(
        catalogJsonEquals(
          <String, Object?>{
            'allOf': <Object?>[
              <String, Object?>{
                'allOf': <Object?>[
                  <String, Object?>{'b': 1},
                  <String, Object?>{'a': 2},
                ],
              },
            ],
          },
          <String, Object?>{
            'allOf': <Object?>[
              <String, Object?>{
                'allOf': <Object?>[
                  <String, Object?>{'a': 2},
                  <String, Object?>{'b': 1},
                ],
              },
            ],
          },
        ),
        isTrue,
      );
    });

    test('an `allOf` whose members differ is not equal', () {
      expect(
        catalogJsonEquals(
          <String, Object?>{
            'allOf': <Object?>[
              <String, Object?>{r'$ref': '${_localRef}Checkable'},
              <String, Object?>{r'$ref': '${_localRef}ComponentCommon'},
            ],
          },
          <String, Object?>{
            'allOf': <Object?>[
              <String, Object?>{r'$ref': '${_localRef}Checkable'},
              <String, Object?>{r'$ref': '${_localRef}Other'},
            ],
          },
        ),
        isFalse,
        reason:
            'D2 compares as a SET of members: a substituted member is a '
            'difference, not a reordering',
      );
    });

    test('an `allOf` with an added or dropped member is not equal', () {
      final Map<String, Object?> two = <String, Object?>{
        'allOf': <Object?>[
          <String, Object?>{r'$ref': '${_localRef}A'},
          <String, Object?>{r'$ref': '${_localRef}B'},
        ],
      };
      expect(
        catalogJsonEquals(two, <String, Object?>{
          'allOf': <Object?>[
            <String, Object?>{r'$ref': '${_localRef}A'},
          ],
        }),
        isFalse,
      );
      expect(
        catalogJsonEquals(<String, Object?>{
          'allOf': <Object?>[
            <String, Object?>{r'$ref': '${_localRef}A'},
          ],
        }, two),
        isFalse,
      );
    });

    test('numbers compare by value across int/double spellings', () {
      expect(
        catalogJsonEquals(
          <String, Object?>{'max': 1},
          <String, Object?>{'max': 1.0},
        ),
        isTrue,
      );
      expect(
        catalogJsonEquals(
          <String, Object?>{'max': 1.0},
          <String, Object?>{'max': 1e0},
        ),
        isTrue,
      );
      expect(
        catalogJsonEquals(
          <String, Object?>{'max': 1.5},
          <String, Object?>{'max': 1},
        ),
        isFalse,
      );
    });

    test('an added or removed key is a difference', () {
      expect(
        catalogJsonEquals(
          <String, Object?>{'a': 1},
          <String, Object?>{'a': 1, 'b': null},
        ),
        isFalse,
        reason:
            'a null-valued key is still a key: the canonical forms differ '
            'in length',
      );
      expect(
        catalogJsonEquals(
          <String, Object?>{'a': 1, 'b': null},
          <String, Object?>{'a': 1},
        ),
        isFalse,
      );
    });

    test('a reordered `required` list is a difference', () {
      expect(
        catalogJsonEquals(
          <String, Object?>{
            'required': <Object?>['a', 'b'],
          },
          <String, Object?>{
            'required': <Object?>['b', 'a'],
          },
        ),
        isFalse,
        reason: 'only `allOf` is an unordered set under D2',
      );
    });

    test('a changed nested value is a difference', () {
      expect(
        catalogJsonEquals(
          <String, Object?>{
            'properties': <String, Object?>{
              'title': <String, Object?>{'type': 'string'},
            },
          },
          <String, Object?>{
            'properties': <String, Object?>{
              'title': <String, Object?>{'type': 'number'},
            },
          },
        ),
        isFalse,
      );
    });

    test(
      'a real exported document equals its own re-serialized text',
      () async {
        final Map<String, Object?> document = await exportedDocument();
        expect(
          catalogJsonEquals(document, jsonDecode(jsonEncode(document))),
          isTrue,
          reason:
              'the round trip through the wire never changes the canonical '
              'form',
        );
      },
    );
  });

  group('generateCatalogJson is deterministic (D25)', () {
    test('two consecutive runs write byte-identical documents', () async {
      final io.Directory first = await exportSingle();
      final io.Directory second = await exportSingle();
      final String a = io.File('${first.path}/out/$kSingleExportName')
          .readAsStringSync();
      final String b = io.File('${second.path}/out/$kSingleExportName')
          .readAsStringSync();
      expect(
        a,
        b,
        reason:
            'D25: the output depends only on the source and the options, '
            'so a second run changes nothing',
      );
    });

    test(
      'a second run over the SAME output directory changes nothing',
      () async {
        final io.Directory project = await exportSingle();
        final String path = '${project.path}/out/$kSingleExportName';
        final String first = io.File(path).readAsStringSync();
        await generateCatalogJson(
          projectDirectory: project.path,
          outputDirectory: '${project.path}/out',
        );
        expect(
          io.File(path).readAsStringSync(),
          first,
          reason: 'rewriting the same document over itself is a no-op',
        );
      },
    );

    test(
      'the pretty and compact spellings of one document are equal under D2',
      () async {
        final Map<String, Object?> pretty = await exportedDocument(
          pretty: true,
        );
        final Map<String, Object?> compact = await exportedDocument(
          pretty: false,
        );
        expect(
          catalogJsonEquals(pretty, compact),
          isTrue,
          reason:
              'pretty/compact is a formatting choice, not a content choice: '
              'the document depends only on the source and the options',
        );
      },
    );
  });

  group('generateCatalogJson check mode', () {
    test(
      'a file that matches the export passes and is left untouched',
      () async {
        final ({io.Directory project, Map<String, Object?> document}) fixture =
            await projectWithExport();
        final String path = '${fixture.project.path}/out/$kSingleExportName';
        final String before = io.File(path).readAsStringSync();

        final CatalogJsonExportResult result = await checkRun(
          fixture.project,
          checkFile: path,
        );
        expect(
          result.exports.single.outputPath,
          path,
          reason: 'the check reports the file it compared',
        );
        expect(io.File(path).readAsStringSync(), before);
      },
    );

    test(
      'a reordered-key copy of the document passes (D2, not text equality)',
      () async {
        final ({io.Directory project, Map<String, Object?> document}) fixture =
            await projectWithExport();

        Object? reverse(Object? value) {
          if (value is Map) {
            return <String, Object?>{
              for (final Object? key in value.keys.toList().reversed)
                '$key': reverse(value[key]),
            };
          }
          if (value is List) return value.map(reverse).toList();
          return value;
        }

        final String path = '${fixture.project.path}/reordered.json';
        io.File(path).writeAsStringSync(_pretty(reverse(fixture.document)));
        final CatalogJsonExportResult result = await checkRun(
          fixture.project,
          checkFile: path,
        );
        expect(result.exports.single.outputPath, path);
        expect(
          io.File(path).readAsStringSync(),
          isNot(
            io.File('${fixture.project.path}/out/$kSingleExportName')
                .readAsStringSync(),
          ),
          reason:
              'the two files are NOT textually identical — only canonically '
              'equal, which is exactly what D2 binds',
        );
      },
    );

    test(
      'a deliberate edit fails with a diagnostic that names the file',
      () async {
        final ({io.Directory project, Map<String, Object?> document}) fixture =
            await projectWithExport();
        final String path = '${fixture.project.path}/out/$kSingleExportName';
        final Map<String, Object?> onDisk = _copy(fixture.document);
        componentOf(onDisk, 'Card')['description'] = 'A hand-edited card.';
        io.File(path).writeAsStringSync(_pretty(onDisk));

        await expectLater(
          checkRun(fixture.project, checkFile: path),
          throwsA(
            isA<CatalogJsonExportException>().having(
              (CatalogJsonExportException error) =>
                  error.diagnostics.join('\n'),
              'diagnostics',
              allOf(contains(kSingleExportName), contains('differ')),
            ),
          ),
          reason:
              'the failure must name the offending file, not just say that '
              'something differs',
        );
      },
    );

    test(
      'a check-mode run never writes: the edit survives the failed check',
      () async {
        final ({io.Directory project, Map<String, Object?> document}) fixture =
            await projectWithExport();
        final String path = '${fixture.project.path}/out/$kSingleExportName';
        final Map<String, Object?> onDisk = _copy(fixture.document);
        componentOf(onDisk, 'Card')['description'] = 'A hand-edited card.';
        final String edited = _pretty(onDisk);
        io.File(path).writeAsStringSync(edited);

        await expectLater(
          checkRun(fixture.project, checkFile: path),
          throwsA(isA<CatalogJsonExportException>()),
        );
        expect(
          io.File(path).readAsStringSync(),
          edited,
          reason:
              'D25: check mode regenerates in memory and compares; it never '
              'overwrites the file it is checking',
        );
      },
    );

    test('a check-mode run creates no output file when none exists', () async {
      final io.Directory project = writeProjectFixture(<String, String>{
        'lib/table_catalog.dart': kExportFixtureSource,
      });
      await expectLater(
        generateCatalogJson(
          projectDirectory: project.path,
          outputDirectory: '${project.path}/out',
          check: true,
        ),
        throwsA(
          isA<CatalogJsonExportException>().having(
            (CatalogJsonExportException error) => error.diagnostics.join('\n'),
            'diagnostics',
            contains('Missing file'),
          ),
        ),
        reason: 'a planned file that is absent on disk is a difference',
      );
      expect(
        io.Directory('${project.path}/out').existsSync(),
        isFalse,
        reason: 'check mode writes nothing, not even the output directory',
      );
    });

    test(
      'a file that is not JSON is reported as a difference, not a crash',
      () async {
        final io.Directory project = writeProjectFixture(<String, String>{
          'lib/table_catalog.dart': kExportFixtureSource,
        });
        final String path = '${project.path}/broken.json';
        io.File(path).writeAsStringSync('{ "catalogId": ');
        await expectLater(
          generateCatalogJson(
            projectDirectory: project.path,
            outputDirectory: '${project.path}/out',
            check: true,
            checkFile: path,
          ),
          throwsA(
            isA<CatalogJsonExportException>().having(
              (CatalogJsonExportException error) =>
                  error.diagnostics.join('\n'),
              'diagnostics',
              allOf(contains('broken.json'), contains('not valid JSON')),
            ),
          ),
        );
      },
    );

    test('--check <file> beside two exported catalogs is refused with a clear '
        'error', () async {
      final io.Directory project = writeProjectFixture(<String, String>{
        'lib/two.dart': kTwoCatalogSource,
      });
      io.File('${project.path}/one.json').writeAsStringSync('{}');
      await expectLater(
        generateCatalogJson(
          projectDirectory: project.path,
          outputDirectory: '${project.path}/out',
          check: true,
          checkFile: '${project.path}/one.json',
        ),
        throwsA(
          isA<CatalogJsonExportException>().having(
            (CatalogJsonExportException error) => error.message,
            'message',
            allOf(contains('--check <file>'), contains('exactly one catalog')),
          ),
        ),
      );
    });

    test('a bare --check compares every planned file and reports each '
        'difference by path', () async {
      final io.Directory project = writeProjectFixture(<String, String>{
        'lib/two.dart': kTwoCatalogSource,
      });
      final String output = '${project.path}/out';
      await generateCatalogJson(
        projectDirectory: project.path,
        outputDirectory: output,
      );

      final String cardPath = '$output/card_catalog_definition.json';
      final Map<String, Object?> card = _copy(
        jsonDecode(io.File(cardPath).readAsStringSync())
            as Map<String, Object?>,
      );
      card['instructions'] = 'hand edited';
      io.File(cardPath).writeAsStringSync(_pretty(card));

      await expectLater(
        generateCatalogJson(
          projectDirectory: project.path,
          outputDirectory: output,
          check: true,
        ),
        throwsA(
          isA<CatalogJsonExportException>().having(
            (CatalogJsonExportException error) => error.diagnostics.join('\n'),
            'diagnostics',
            allOf(
              contains('card_catalog_definition.json'),
              isNot(contains('table_catalog_definition.json')),
            ),
          ),
        ),
        reason:
            'the report names the one file that differs and not the one '
            'that matches',
      );
    });

    test('a bare --check passes when every planned file matches', () async {
      final io.Directory project = writeProjectFixture(<String, String>{
        'lib/two.dart': kTwoCatalogSource,
      });
      final String output = '${project.path}/out';
      await generateCatalogJson(
        projectDirectory: project.path,
        outputDirectory: output,
      );
      final CatalogJsonExportResult result = await generateCatalogJson(
        projectDirectory: project.path,
        outputDirectory: output,
        check: true,
      );
      expect(
        result.exports
            .map((CatalogJsonExportEntry entry) => entry.outputPath)
            .toSet(),
        <String>{
          '$output/table_catalog_definition.json',
          '$output/card_catalog_definition.json',
        },
        reason: 'a bare --check reports every planned file it compared',
      );
    });

    test('an option change is a difference the check reports', () async {
      final io.Directory project = await exportSingle();
      await expectLater(
        checkRun(project, protocolVersionOverride: '1.0'),
        throwsA(
          isA<CatalogJsonExportException>().having(
            (CatalogJsonExportException error) => error.diagnostics.join('\n'),
            'diagnostics',
            contains('Changed file'),
          ),
        ),
        reason:
            'the fixture declares no protocolVersion, so overriding it '
            'changes the document',
      );
    });
  });

  group('the generate_catalog_json CLI wires --check through', () {
    late final String cliSource;

    setUpAll(() {
      final io.File bin = io.File(
        '${io.Directory.current.absolute.path}/bin/generate_catalog_json.dart',
      );
      expect(
        bin.existsSync(),
        isTrue,
        reason: 'the export CLI must exist at bin/generate_catalog_json.dart',
      );
      cliSource = bin.readAsStringSync();
    });

    test('the usage documents --check', () {
      expect(
        cliSource,
        contains('--check'),
        reason: 'the option must be documented in the usage text',
      );
    });

    test('a check difference is reported on stderr and exits 1', () {
      final RegExp catches = RegExp(
        r'on CatalogJsonExportException catch \((\w+)\) \{',
      );
      final RegExpMatch? match = catches.firstMatch(cliSource);
      expect(
        match,
        isNotNull,
        reason:
            'the CLI must catch CatalogJsonExportException — the throw '
            'check mode produces on any difference',
      );

      final String body = cliSource.substring(match!.end);
      final int end = body.indexOf('\n  }');
      expect(end, isNonNegative, reason: 'unbalanced handler in the CLI');
      final String handler = body.substring(0, end);
      expect(
        handler,
        contains('exitCode = 1'),
        reason: 'a check difference must exit 1 (D25): $handler',
      );
      expect(
        handler,
        contains('stderr'),
        reason: 'the difference must be reported, not swallowed: $handler',
      );
      expect(
        handler,
        contains('diagnostics'),
        reason: 'the per-file differences must reach the developer: $handler',
      );
    });

    test('a successful check run exits 0', () {
      expect(
        RegExp(r'exitCode = 0').hasMatch(cliSource),
        isTrue,
        reason:
            'the success path must exit 0, so a passing --check is not '
            'indistinguishable from a failure',
      );
    });

    test(
      'the check flag and the optional check file reach the library call',
      () {
        expect(
          cliSource,
          allOf(contains('check: check'), contains('checkFile: checkFile')),
          reason:
              'the CLI must forward both to generateCatalogJson rather than '
              'reimplementing the comparison',
        );
      },
    );
  });
}
