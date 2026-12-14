/// CLI: export `@A2uiGenCatalog` definitions from a Dart project as A2UI catalog
/// JSON documents. Thin `main()` over [generateCatalogJson].
library;

import 'dart:io' as io;

import 'package:a2uigen/src/catalog_json_export.dart';

const String _usage = '''
Usage:
  dart run a2uigen:generate_catalog_json <project-directory> <output-directory> [options]

Required positional arguments:
  <project-directory>   Dart/Flutter project root containing pubspec.yaml and
                        .dart_tool/package_config.json.
  <output-directory>    Directory where catalog JSON files are written.

Options:
  --catalog <name>           Generate only catalogs whose definition class name
                             or catalog id matches; may be repeated.
  --pretty / --no-pretty     Pretty-print JSON (default: pretty).
  --stdout                   Print generated JSON paths / summary to stdout
                             (diagnostic; default: on).
  --check [file]             Compare the exported document with a file under the
                             D2 canonical form and exit 1 on any difference.
                             Does not overwrite files.
  --title <text>             Override exported catalog title for selected
                             catalogs in this run.
  --description <text>       Override exported catalog description for selected
                             catalogs in this run.
  --protocol-version <ver>   Override exported catalog protocol version for
                             selected catalogs in this run.
  --help, -h                 Show this usage.
''';

Future<void> main(List<String> args) async {
  final List<String> positionals = <String>[];
  final List<String> catalogSelectors = <String>[];
  bool pretty = true;
  bool stdoutDiagnostic = true;
  bool check = false;
  String? checkFile;
  String? titleOverride;
  String? descriptionOverride;
  String? protocolVersionOverride;

  for (int i = 0; i < args.length; i++) {
    final String arg = args[i];
    if (arg == '--help' || arg == '-h') {
      io.stderr.writeln(_usage);
      io.exitCode = 0;
      return;
    }
    if (arg == '--pretty') {
      pretty = true;
      continue;
    }
    if (arg == '--no-pretty') {
      pretty = false;
      continue;
    }
    if (arg == '--stdout') {
      stdoutDiagnostic = true;
      continue;
    }
    if (arg == '--check') {
      check = true;
      // Optional file argument: `--check <file>` compares against that file.
      if (i + 1 < args.length && !args[i + 1].startsWith('-')) {
        final String next = args[i + 1];
        if (positionals.length >= 2 || next.endsWith('.json')) {
          checkFile = next;
          i++;
        }
      }
      continue;
    }
    if (arg == '--catalog' ||
        arg == '--title' ||
        arg == '--description' ||
        arg == '--protocol-version') {
      if (i + 1 >= args.length) {
        io.stderr.writeln('Missing value for "$arg".');
        io.stderr.writeln();
        io.stderr.writeln(_usage);
        io.exitCode = 64;
        return;
      }
      final String value = args[++i];
      switch (arg) {
        case '--catalog':
          catalogSelectors.add(value);
        case '--title':
          titleOverride = value;
        case '--description':
          descriptionOverride = value;
        case '--protocol-version':
          protocolVersionOverride = value;
      }
      continue;
    }
    if (arg.startsWith('--')) {
      io.stderr.writeln('Unknown argument "$arg".');
      io.stderr.writeln();
      io.stderr.writeln(_usage);
      io.exitCode = 64;
      return;
    }
    positionals.add(arg);
  }

  if (positionals.length != 2) {
    io.stderr.writeln(
      positionals.isEmpty
          ? 'Missing required arguments: <project-directory> <output-directory>.'
          : 'Expected 2 positional arguments: <project-directory> <output-directory>.',
    );
    io.stderr.writeln();
    io.stderr.writeln(_usage);
    io.exitCode = 64;
    return;
  }

  final String projectDirectory = positionals[0];
  final String outputDirectory = positionals[1];

  try {
    final CatalogJsonExportResult result = await generateCatalogJson(
      projectDirectory: projectDirectory,
      outputDirectory: outputDirectory,
      catalogSelectors: catalogSelectors,
      pretty: pretty,
      titleOverride: titleOverride,
      descriptionOverride: descriptionOverride,
      protocolVersionOverride: protocolVersionOverride,
      onWarning: (String message) => io.stderr.writeln(message),
      check: check,
      checkFile: checkFile,
    );
    if (stdoutDiagnostic) {
      for (final CatalogJsonExportEntry entry in result.exports) {
        io.stdout.writeln(entry.outputPath);
      }
    }
    io.exitCode = 0;
  } on CatalogJsonExportException catch (error) {
    for (final String diagnostic in error.diagnostics) {
      io.stderr.writeln(diagnostic);
    }
    io.exitCode = 1;
  } on CatalogJsonExportFailure catch (error) {
    io.stderr.writeln(error.message);
    io.stderr.writeln(error.sourcePath);
    io.exitCode = 1;
  } on Object catch (error) {
    io.stderr.writeln('$error');
    io.exitCode = 1;
  }
}
