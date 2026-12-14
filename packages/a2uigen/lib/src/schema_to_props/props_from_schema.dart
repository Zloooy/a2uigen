/// CLI entry for `props_from_schema`: reads catalog JSON documents and writes
/// the 0.4.0 props/args surface (D24).
library;

import 'catalog_loader.dart';
import 'props_class_emitter.dart';

/// Runs the `props_from_schema` CLI.
///
/// Returns 0 on success and non-zero on any usage or input error. File I/O is
/// injected via [read]/[write]/[stderr] for tests.
Future<int> propsFromSchema(
  List<String> args, {
  required String Function(String path) read,
  required void Function(String path, String content) write,
  required void Function(String message) stderr,
  void Function(String message)? stdout,
}) async {
  final void Function(String message) out = stdout ?? stderr;
  final List<String> catalogPaths = <String>[];
  String? outDir;
  bool check = false;
  for (int i = 0; i < args.length; i++) {
    final String arg = args[i];
    if (arg == '--help' || arg == '-h') {
      stderr(_usage);
      return 0;
    }
    if (arg == '--check') {
      check = true;
      continue;
    }
    if (!arg.startsWith('--')) {
      stderr('Unknown argument "$arg".\n\n$_usage');
      return 64;
    }
    final String name = arg.substring(2);
    if (name == 'catalog' || name == 'out') {
      if (i + 1 >= args.length) {
        stderr('Missing value for "$arg".\n\n$_usage');
        return 64;
      }
      final String value = args[++i];
      if (name == 'catalog') {
        catalogPaths.add(value);
      } else {
        outDir = value;
      }
      continue;
    }
    // Keep `--writable` accepted for backward compat (ignored in 0.4.0 surface).
    if (name == 'writable') {
      if (i + 1 >= args.length) {
        stderr('Missing value for "$arg".\n\n$_usage');
        return 64;
      }
      i++;
      continue;
    }
    stderr('Unknown argument "$arg".\n\n$_usage');
    return 64;
  }

  if (catalogPaths.isEmpty) {
    stderr('Missing required option "--catalog".\n\n$_usage');
    return 64;
  }
  if (outDir == null) {
    stderr('Missing required option "--out".\n\n$_usage');
    return 64;
  }

  final PropsClassEmitter emitter = PropsClassEmitter();
  final PropsCoverageReport totalCoverage = PropsCoverageReport();
  final List<String> differences = <String>[];
  for (final String catalogPath in catalogPaths) {
    final String source;
    try {
      source = read(catalogPath);
    } on Object catch (error) {
      stderr('Cannot read catalog file "$catalogPath": $error');
      return 66;
    }
    final LoadedCatalog? loaded = loadCatalogDocument(
      source,
      path: catalogPath,
      stderr: stderr,
    );
    if (loaded == null) {
      return 66;
    }
    try {
      final CatalogEmission emission = emitter.emitCatalog(loaded);
      totalCoverage.add(emission.coverage);
      for (final MapEntry<String, String> entry in emission.files.entries) {
        final String path = _join(outDir, entry.key);
        final bool isScaffold = emission.scaffoldFiles.contains(entry.key);
        // D24: scaffolds created only when absent.
        String? existing;
        var exists = false;
        try {
          existing = read(path);
          exists = true;
        } on Object {
          exists = false;
        }
        if (isScaffold && exists) {
          continue;
        }
        if (check) {
          if (!exists) {
            differences.add('Missing file: $path');
          } else if (existing != entry.value) {
            differences.add('Changed file: $path');
          }
          continue;
        }
        write(path, entry.value);
      }
    } on Object catch (error) {
      stderr('Cannot generate props classes from "$catalogPath": $error');
      return 66;
    }
  }
  // D25: every run prints a coverage report.
  out(totalCoverage.format());
  if (check && differences.isNotEmpty) {
    for (final String diff in differences) {
      stderr(diff);
    }
    stderr('${differences.length} file(s) differ.');
    return 1;
  }
  return 0;
}

const String _usage = '''
Usage: dart run a2uigen:props_from_schema --catalog <file.json> [--catalog <file.json> ...] \\
    --out <dir> [--check]

Reads catalog JSON documents and writes the 0.4.0 @A2uiGenProps() surface into
--out: one props file per component, one args file per function, and one
catalog definition file per catalog. Existing scaffold component/function
classes are not overwritten.

Options:
  --check   Regenerate in memory, compare with files on disk, and exit 1 on any
            difference. Does not overwrite files.''';

String _join(String dir, String fileName) {
  if (dir.endsWith('/')) return '$dir$fileName';
  return '$dir/$fileName';
}
