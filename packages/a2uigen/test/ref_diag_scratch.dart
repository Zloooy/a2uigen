// Scratch diagnostic, NOT part of the suite (name keeps `flutter test` away).
// Pins which element a host-declared `A2uiGenNodeRef` lexeme resolves to when the
// trusted a2ui_core barrel declares a same-named shell. Delete after diagnosis.
import 'package:analyzer/dart/element/element.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:a2uigen/src/props_reader.dart';

import 'synthetic_library.dart';

void main() {
  test('scratch: which element does the ref lexeme resolve to', () async {
    final LibraryElement host = await resolveSyntheticLibraryWith(
      <SyntheticFile>[
        const SyntheticFile(
          kA2uiAnnotationCanonicalUri,
          kCanonicalAnnotationStandIns,
        ),
        const SyntheticFile(
          kA2uiGenNodeCanonicalUri,
          kCanonicalA2uiGenNodeStandIn,
        ),
        const SyntheticFile(
          'package:a2uigen_annotation/a2uigen_annotation.dart',
          kCanonicalAnnotationBarrel,
        ),
        const SyntheticFile(kA2uiCoreUri, kA2uiCoreRefStandIns),
        SyntheticFile(
          'package:my_app/lib/diag.dart',
          "import 'package:a2ui_core/a2ui_core.dart';\n"
              '@A2uiGenProps()\n'
              'abstract class P({@A2uiGenChild() final A2uiGenNodeRef? body});\n',
          importsCanonicalAnnotations: true,
        ),
      ],
      entryUri: 'package:my_app/lib/diag.dart',
      fullyResolveAllFiles: true,
    );
    final InterfaceElement p = classNamed(host, 'P');
    print('--- scratch: host classes ---');
    for (final InterfaceElement c in host.classes) {
      print('${c.name} @ ${c.library.uri}');
    }
    print('--- scratch: P fields ---');
    for (final FieldElement f in p.fields) {
      print('${f.name}: ${f.type} element=${f.type}');
    }
    final PropsReader reader = PropsReader();
    try {
      reader.readProps(p);
      print('--- scratch: readProps OK');
    } catch (e) {
      print('--- scratch: readProps threw: $e');
    }
  });
}
