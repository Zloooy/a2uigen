// Recreates the vendored published catalogs this directory holds.
//
//   cd packages/a2uigen && dart test/fixtures/catalogs/vendor.dart
//
// Copies, byte-for-byte and with no other change, the two published A2UI basic
// catalog documents plus the upstream license from the `a2ui/` checkout in this
// workspace into this directory. `test/round_trip_test.dart` compares the
// fixture bytes against the same upstream files, so a fixture edited by hand
// fails that test; run this script to refresh them instead.
//
// See NOTICE for provenance and the Apache-2.0 notice.
library;

import 'dart:io' as io;

/// Each entry: the upstream document and the fixture it must equal.
const Map<String, String> _copies = <String, String>{
  '../../../../a2ui/catalogs/basic/v1/catalog.json': 'basic_v1_catalog.json',
  '../../../../a2ui/catalogs/basic/v0_9/catalog.json':
      'basic_v0_9_catalog.json',
  '../../../../a2ui/LICENSE': 'LICENSE',
};

void main() {
  final io.Directory here = io.File.fromUri(io.Platform.script).parent;
  int failed = 0;
  _copies.forEach((String upstream, String fixture) {
    final io.File source = io.File.fromUri(upstreamUri(upstream, here.path));
    if (!source.existsSync()) {
      io.stderr.writeln('MISSING  $upstream');
      failed++;
      return;
    }
    final List<int> bytes = source.readAsBytesSync();
    final io.File target = io.File('${here.path}/$fixture');
    target.writeAsBytesSync(bytes);
    final bool identical = _same(target.readAsBytesSync(), bytes);
    io.stdout.writeln(
      '${identical ? "OK      " : "CORRUPT "} $fixture  '
      '${bytes.length} bytes  <- $upstream',
    );
    if (!identical) failed++;
  });
  if (failed > 0) io.exitCode = 1;
}

/// The absolute uri of [upstream], which is relative to the package root.
Uri upstreamUri(String upstream, String fixtureDirectory) =>
    Uri.file('$fixtureDirectory/$upstream').normalizePath();

bool _same(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
