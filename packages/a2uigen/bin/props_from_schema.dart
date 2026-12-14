/// CLI: schemas → annotated `@A2uiGenProps()` files. Thin `main()` over
/// [propsFromSchema].
library;

import 'dart:io' as io;

import 'package:a2uigen/src/schema_to_props/props_from_schema.dart';

Future<void> main(List<String> args) async {
  io.exitCode = await propsFromSchema(
    args,
    read: (String path) => io.File(path).readAsStringSync(),
    write: (String path, String content) {
      final io.File file = io.File(path);
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(content);
    },
    stderr: (String message) => io.stderr.writeln(message),
    stdout: (String message) => io.stdout.writeln(message),
  );
}
