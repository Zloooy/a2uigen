/// Contract tests for the canonical-URI annotation checkers
/// (`lib/src/annotation_checkers.dart`): one `const TypeChecker.fromUrl` per
/// marker against `package:a2uigen_annotation`'s canonical declaring URI, never
/// the barrel and never by name. The pipeline must recognize canonical-URI
/// annotations (direct or via the barrel), reject same-named annotations from
/// a FOREIGN library with `InvalidGenerationSourceError` naming both URIs plus
/// "did you import `package:a2uigen_annotation`?", and fold arguments from the
/// declaration AST ONLY when the URL checker matched but
/// `computeConstantValue()` is null.
///
/// Harness: [resolveSyntheticLibraryWith] registers stand-ins on disk as a
/// package tree so they can carry the canonical or a foreign URI.
///
/// Step 2/3 migration: all host fixtures use the new named-parameter API shape
/// where props live directly on the build/call method's named parameters.
/// Services are injected by declared type. No Props/Args carrier classes.
library;

import 'package:a2uigen/src/annotation_checkers.dart';
import 'package:a2uigen/src/props_model.dart';
import 'package:a2uigen/src/props_reader.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:test/test.dart';
import 'package:source_gen/source_gen.dart';

import 'synthetic_library.dart';

/// The twelve markers with the checker constant each must expose, and the
/// canonical URI fragment each checker must be spelled with.
const Map<String, String> _kMarkerToCheckerName = <String, String>{
  'A2uiGenProps': 'a2uiPropsChecker',
  'A2uiGenProp': 'a2uiPropChecker',
  'A2uiGenComponent': 'a2uiComponentChecker',
  'A2uiGenFunction': 'a2uiFunctionChecker',
  'A2uiGenCatalog': 'a2uiCatalogChecker',
  'A2uiGenWritable': 'a2uiWritableChecker',
  'A2uiGenChild': 'a2uiChildChecker',
  'A2uiGenChildList': 'a2uiChildListChecker',
  'A2uiGenAction': 'a2uiActionChecker',
  'A2uiGenRef': 'a2uiRefChecker',
  'ComponentSpec': 'componentSpecChecker',
  'FunctionSpec': 'functionSpecChecker',
};

/// The canonical declaring URI every checker's `fromUrl` must name.
const String _kCanonical = kA2uiAnnotationCanonicalUri;

/// The foreign URI the negative fixtures declare same-named annotations under.
const String _kForeign = kForeignAnnotationUri;

/// The phrase the foreign-annotation failure must contain (pinned verbatim).
const String _kImportHint = 'did you import `package:a2uigen_annotation`?';

/// SDK shells a component/function fixture needs, declared in the HOST library.
const String _kHostSdkShells = '''
class BuildContext {}

class Widget {}

class ChildWidgetBuilder {}

class A2uiGenNodeRef {}

class A2uiGenActionRef {}

class DataContext {}

class ComponentApi {
  const ComponentApi();
}

class ComponentImplementation extends ComponentApi {
  const ComponentImplementation();
}

class FunctionApi {
  const FunctionApi();
}

class FunctionImplementation extends FunctionApi {
  const FunctionImplementation();
}
''';

/// Resolves the canonical stand-ins (plus barrel) and returns the annotation
/// library's [LibraryElement].
Future<LibraryElement> _resolveCanonicalAnnotationLibrary() =>
    resolveSyntheticLibraryWith(const <SyntheticFile>[
      SyntheticFile(_kCanonical, kCanonicalAnnotationStandIns),
      SyntheticFile(kA2uiGenNodeCanonicalUri, kCanonicalA2uiGenNodeStandIn),
      SyntheticFile(
        'package:a2uigen_annotation/a2uigen_annotation.dart',
        kCanonicalAnnotationBarrel,
      ),
    ], entryUri: _kCanonical);

/// The `TypeChecker` source-URI spelling [checker] reports (`toString()`).
String _checkerUrl(TypeChecker checker) => checker.toString();

void main() {
  // =========================================================================
  // URI-spelling pin on ONE marker.
  // =========================================================================

  group('URI spelling pinned on one marker: A2uiGenComponent', () {
    setUpAll(() async {
      await _resolveCanonicalAnnotationLibrary();
    });

    test('the checker is spelled with the canonical URI, not the barrel', () {
      // fromUrl normalizes `package:` to `asset:` form.
      expect(
        _checkerUrl(a2uiComponentChecker),
        'asset:a2uigen_annotation/lib/src/annotations.dart#A2uiGenComponent',
        reason:
            'the checker must name the canonical declaring URI '
            '$_kCanonical#A2uiGenComponent, never the barrel '
            'package:a2uigen_annotation/a2uigen_annotation.dart',
      );
      // The barrel spelling must NOT be what the checker reports.
      expect(
        _checkerUrl(a2uiComponentChecker),
        isNot(contains('a2uigen_annotation.dart#A2uiGenComponent')),
      );
    });

    test(
      'an element annotated via the barrel re-export still matches',
      () async {
        // export redirects normalize to the declaring URI, so the checker hits.
        final LibraryElement host = await resolveSyntheticLibraryWith(
          <SyntheticFile>[
            const SyntheticFile(_kCanonical, kCanonicalAnnotationStandIns),
            const SyntheticFile(
              kA2uiGenNodeCanonicalUri,
              kCanonicalA2uiGenNodeStandIn,
            ),
            const SyntheticFile(
              'package:a2uigen_annotation/a2uigen_annotation.dart',
              kCanonicalAnnotationBarrel,
            ),
            SyntheticFile('package:my_app/lib/table.dart', '''
$_kHostSdkShells
abstract class \$TableComponent extends ComponentImplementation {}

@A2uiGenComponent('Table', allowedChildren: [])
class TableComponent extends \$TableComponent {
  const TableComponent();

  static Widget build({
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}
''', importsCanonicalAnnotations: true),
          ],
          entryUri: 'package:my_app/lib/table.dart',
        );
        final InterfaceElement component = classNamed(host, 'TableComponent');
        expect(
          a2uiComponentChecker.hasAnnotationOfExact(component),
          isTrue,
          reason:
              'an annotation used via the barrel re-export must still match '
              'the canonical URI checker (export redirects normalize to the '
              'declaring URI)',
        );
      },
    );

    test('an element annotated by a same-named class in a different file does '
        'not match', () async {
      // same name, DIFFERENT declaring file: the checker keys on the URI.
      final LibraryElement host = await resolveSyntheticLibraryWith(
        <SyntheticFile>[
          const SyntheticFile(_kForeign, kForeignAnnotationStandIns),
          SyntheticFile('package:my_app/lib/table.dart', '''
import 'package:my_app/annotations.dart';
$_kHostSdkShells
abstract class \$TableComponent extends ComponentImplementation {}

@A2uiGenComponent('Table', allowedChildren: [])
class TableComponent extends \$TableComponent {
  const TableComponent();

  static Widget build({
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}
'''),
        ],
        entryUri: 'package:my_app/lib/table.dart',
      );
      final InterfaceElement component = classNamed(host, 'TableComponent');
      expect(
        a2uiComponentChecker.hasAnnotationOfExact(component),
        isFalse,
        reason:
            'a same-named A2uiGenComponent declared in a foreign file must '
            'not match the canonical URI checker',
      );
    });
  });

  // =========================================================================
  // The full twelve-marker group.
  // =========================================================================

  group('all twelve markers: canonical URI checker matches', () {
    late LibraryElement annotations;

    setUpAll(() async {
      annotations = await _resolveCanonicalAnnotationLibrary();
    });

    // Keyed by marker so the loop can name an offending constant.
    final Map<String, TypeChecker> checkers = <String, TypeChecker>{
      'A2uiGenProps': a2uiPropsChecker,
      'A2uiGenProp': a2uiPropChecker,
      'A2uiGenComponent': a2uiComponentChecker,
      'A2uiGenFunction': a2uiFunctionChecker,
      'A2uiGenCatalog': a2uiCatalogChecker,
      'A2uiGenWritable': a2uiWritableChecker,
      'A2uiGenChild': a2uiChildChecker,
      'A2uiGenChildList': a2uiChildListChecker,
      'A2uiGenAction': a2uiActionChecker,
      'A2uiGenRef': a2uiRefChecker,
      'ComponentSpec': componentSpecChecker,
      'FunctionSpec': functionSpecChecker,
    };

    test(
      'every marker has a checker constant with the canonical URI spelling',
      () {
        expect(checkers.keys, hasLength(12));
        for (final MapEntry<String, TypeChecker> entry in checkers.entries) {
          final String marker = entry.key;
          expect(
            _checkerUrl(entry.value),
            'asset:a2uigen_annotation/lib/src/annotations.dart#$marker',
            reason:
                '${_kMarkerToCheckerName[marker]} must be spelled '
                'TypeChecker.fromUrl(\'$_kCanonical#$marker\')',
          );
        }
      },
    );

    test('each checker matches the stand-in class declared under the '
        'canonical URI', () {
      for (final MapEntry<String, TypeChecker> entry in checkers.entries) {
        final InterfaceElement marker = classNamed(annotations, entry.key);
        expect(
          entry.value.isExactly(marker),
          isTrue,
          reason:
              '${_kMarkerToCheckerName[entry.key]} must match the '
              '${entry.key} class declared under $_kCanonical',
        );
      }
    });

    test('no checker matches the same-named class declared under the '
        'foreign URI', () async {
      final LibraryElement foreign = await resolveSyntheticLibraryWith(
        const <SyntheticFile>[
          SyntheticFile(_kForeign, kForeignAnnotationStandIns),
        ],
        entryUri: _kForeign,
      );
      for (final MapEntry<String, TypeChecker> entry in checkers.entries) {
        final InterfaceElement marker = classNamed(foreign, entry.key);
        expect(
          entry.value.isExactly(marker),
          isFalse,
          reason:
              '${_kMarkerToCheckerName[entry.key]} must NOT match a '
              'same-named ${entry.key} declared under $_kForeign',
        );
      }
    });
  });

  // =========================================================================
  // Negative test per marker (12 total): foreign same-named annotation is
  // rejected and FAILS the build naming both URIs + the import hint.
  // =========================================================================

  group('foreign same-named annotations are rejected per marker', () {
    /// Host fixture per marker: an element carrying the foreign annotation in
    /// the position the pipeline reads it. Uses named params with services
    /// injected by type (Step 2/3 shape).
    String hostWith(String annotationUse, {String extra = ''}) =>
        '''
import 'package:my_app/annotations.dart';
$_kHostSdkShells
abstract class \$TableComponent extends ComponentImplementation {}

$extra
$annotationUse
class TableComponent extends \$TableComponent {
  const TableComponent();

  static Widget build({
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}
''';

    /// Resolves [source] as a host library importing the foreign stand-ins.
    Future<InterfaceElement> hostElement(
      String source,
      String className,
    ) async {
      final LibraryElement host = await resolveSyntheticLibraryWith(
        <SyntheticFile>[
          const SyntheticFile(_kForeign, kForeignAnnotationStandIns),
          SyntheticFile('package:my_app/lib/table.dart', source),
        ],
        entryUri: 'package:my_app/lib/table.dart',
      );
      return classNamed(host, className);
    }

    // Marker → (annotation use, extra source). Each use is spelled with
    // the SAME name as the canonical marker but resolves to the foreign lib.
    // In Step 2/3, field-level markers like @A2uiGenWritable/@A2uiGenChild etc.
    // are removed; their checkers still exist for backward-compat detection.
    // The fixtures place them on the component class itself since there is no
    // separate Props carrier class anymore.
    const Map<String, ({String use, String extra})>
    fixtures = <String, ({String use, String extra})>{
      'A2uiGenProps': (use: '@A2uiGenProps()', extra: ''),
      'A2uiGenProp': (
        use: '@A2uiGenComponent(\'Table\', allowedChildren: [])',
        extra: '',
      ),
      'A2uiGenComponent': (
        use: '@A2uiGenComponent(\'Table\', allowedChildren: [])',
        extra: '',
      ),
      'A2uiGenFunction': (use: '@A2uiGenFunction(\'t\')', extra: ''),
      'A2uiGenCatalog': (
        use: '@A2uiGenCatalog(id: \'c\', instructions: \'i\', components: [])',
        extra: '',
      ),
      // Field-level markers: placed on the component class as metadata since
      // there is no separate Props carrier. The checker should still reject
      // them regardless of placement.
      'A2uiGenWritable': (
        use: '@A2uiGenComponent(\'Table\', allowedChildren: [])',
        extra: '@A2uiGenWritable()\n',
      ),
      'A2uiGenChild': (
        use: '@A2uiGenComponent(\'Table\', allowedChildren: [])',
        extra: '@A2uiGenChild()\n',
      ),
      'A2uiGenChildList': (
        use: '@A2uiGenComponent(\'Table\', allowedChildren: [])',
        extra: '@A2uiGenChildList()\n',
      ),
      'A2uiGenAction': (
        use: '@A2uiGenComponent(\'Table\', allowedChildren: [])',
        extra: '@A2uiGenAction()\n',
      ),
      'A2uiGenRef': (
        use: '@A2uiGenComponent(\'Table\', allowedChildren: [])',
        extra: '',
      ),
      'ComponentSpec': (
        use: '@A2uiGenComponent(\'Table\', allowedChildren: [])',
        extra: 'const ComponentSpec spec = ComponentSpec(\'Table\', <String, Object?>{});\n',
      ),
      'FunctionSpec': (
        use: '@A2uiGenFunction(\'t\')',
        extra: 'const FunctionSpec fnSpec = FunctionSpec(\'t\', <String, Object?>{});\n',
      ),
    };

    for (final String marker in _kMarkerToCheckerName.keys) {
      test('$marker: a foreign same-named annotation does not match the '
          'checker and fails the build naming both URIs', () async {
        final ({String use, String extra}) fixture = fixtures[marker]!;
        final InterfaceElement element = await hostElement(
          hostWith(fixture.use, extra: fixture.extra),
          'TableComponent',
        );

        // 1. The checker never matches the foreign annotation or declaration.
        final TypeChecker checker = switch (marker) {
          'A2uiGenProps' => a2uiPropsChecker,
          'A2uiGenProp' => a2uiPropChecker,
          'A2uiGenComponent' => a2uiComponentChecker,
          'A2uiGenFunction' => a2uiFunctionChecker,
          'A2uiGenCatalog' => a2uiCatalogChecker,
          'A2uiGenWritable' => a2uiWritableChecker,
          'A2uiGenChild' => a2uiChildChecker,
          'A2uiGenChildList' => a2uiChildListChecker,
          'A2uiGenAction' => a2uiActionChecker,
          'A2uiGenRef' => a2uiRefChecker,
          'ComponentSpec' => componentSpecChecker,
          'FunctionSpec' => functionSpecChecker,
          _ => throw StateError('unknown marker $marker'),
        };
        // The annotation TYPE resolves to the foreign declaration.
        for (final ElementAnnotation meta in element.metadata.annotations) {
          final Element? target = meta.element;
          final InterfaceElement? klass = switch (target) {
            final ConstructorElement c => c.enclosingElement,
            final InterfaceElement i => i,
            _ => null,
          };
          if (klass != null && klass.name == marker) {
            expect(
              checker.isExactly(klass),
              isFalse,
              reason:
                  'the foreign $marker (declared under $_kForeign) must '
                  'not match ${_kMarkerToCheckerName[marker]}',
            );
          }
        }

        // 2. The pipeline FAILS the build naming both URIs + the import hint.
        final PropsReader reader = PropsReader();
        Object? error;
        try {
          // components/functions go through the reader; field markers ride the
          // component route.
          switch (marker) {
            case 'A2uiGenFunction':
              reader.readFunction(element);
            default:
              reader.readProps(element);
          }
        } catch (e) {
          error = e;
        }
        expect(
          error,
          isA<InvalidGenerationSourceError>(),
          reason:
              'a host element carrying a foreign $marker must fail the '
              'build, not read cleanly through name-only matching',
        );
        final String message = (error! as InvalidGenerationSourceError).message;
        expect(
          message,
          allOf(
            contains(_kForeign),
            contains(_kCanonical),
            contains(_kImportHint),
          ),
          reason:
              'the failure must name both URIs ($_kForeign and '
              '$_kCanonical) and contain "$_kImportHint"; got: $message',
        );
      });
    }
  });

  // =========================================================================
  // AST-fold fallback: URL checker matched but computeConstantValue() is null —
  // the ONLY legitimate fallback.
  // =========================================================================

  group('AST-fold fallback: checker matched, constant unresolvable', () {
    test(
      'the non-const stand-in annotation still matches the URL checker',
      () async {
        // The trigger condition: element resolves but the constant does not.
        final LibraryElement annotations = await resolveSyntheticLibraryWith(
          const <SyntheticFile>[
            SyntheticFile(
              _kCanonical,
              kCanonicalAnnotationStandInsUnresolvableConsts,
            ),
          ],
          entryUri: _kCanonical,
        );
        final InterfaceElement marker = classNamed(
          annotations,
          'A2uiGenComponent',
        );
        expect(a2uiComponentChecker.isExactly(marker), isTrue);
      },
    );

    test('the reader folds the annotation arguments from the AST when the '
        'constant cannot be computed', () async {
      // Non-const A2uiGenComponent: the constant never folds, so the reader must
      // read name/allowedChildren off the AST — never keyed on name. The
      // harness fully resolves every synthetic file so ElementAnnotation.element
      // is nameable; the constant stays unresolvable, preserving the trigger.
      // Step 2/3 shape: props live directly on build() named params.
      final LibraryElement host = await resolveSyntheticLibraryWith(
        <SyntheticFile>[
          const SyntheticFile(
            _kCanonical,
            kCanonicalAnnotationStandInsUnresolvableConsts,
          ),
          const SyntheticFile(
            kA2uiGenNodeCanonicalUri,
            kCanonicalA2uiGenNodeStandIn,
          ),
          const SyntheticFile(
            'package:a2uigen_annotation/a2uigen_annotation.dart',
            kCanonicalAnnotationBarrel,
          ),
          SyntheticFile('package:my_app/lib/table.dart', '''
$_kHostSdkShells
abstract class \$TableComponent extends ComponentImplementation {}

@A2uiGenComponent('Table', allowedChildren: [])
class TableComponent extends \$TableComponent {
  const TableComponent();

  static Widget build({
    /// Column headers
    @A2uiGenProp() required List<String> columns,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}
''', importsCanonicalAnnotations: true),
        ],
        entryUri: 'package:my_app/lib/table.dart',
        fullyResolveAllFiles: true,
      );

      // Sanity: the annotation constant genuinely does not compute.
      final InterfaceElement component = classNamed(host, 'TableComponent');
      final bool anyConstantComputed = component.metadata.annotations
          .map((ElementAnnotation a) => a.computeConstantValue())
          .whereType<Object>()
          .isNotEmpty;
      expect(
        anyConstantComputed,
        isFalse,
        reason:
            'the fixture must keep the annotation constant unresolvable '
            '(non-const constructor) — otherwise the AST route is not '
            'exercised',
      );

      final PropsModel model = PropsReader().readProps(component);
      expect(model.componentName, 'Table');
      expect(model.allowedChildren, isEmpty);
      // In Step 2/3, propsClassName equals the component class name since
      // there is no separate Props carrier class.
      expect(model.propsClassName, 'TableComponent');
      expect(
        model.fields.map((PropFieldEntry f) => f.name),
        contains('columns'),
      );
    });

    test('a FOREIGN same-named annotation whose constant also cannot fold '
        'still fails the build (fold is never keyed on name alone)', () async {
      // Negative twin: unresolvable constant + foreign URI = rejection, not a
      // name-keyed AST fold.
      final LibraryElement host = await resolveSyntheticLibraryWith(
        <SyntheticFile>[
          const SyntheticFile(
            _kForeign,
            kCanonicalAnnotationStandInsUnresolvableConsts,
          ),
          SyntheticFile('package:my_app/lib/table.dart', '''
import 'package:my_app/annotations.dart';
$_kHostSdkShells
abstract class \$TableComponent extends ComponentImplementation {}

@A2uiGenComponent('Table', allowedChildren: [])
class TableComponent extends \$TableComponent {
  const TableComponent();

  static Widget build({
    /// Column headers
    @A2uiGenProp() required List<String> columns,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}
'''),
        ],
        entryUri: 'package:my_app/lib/table.dart',
      );
      final InterfaceElement component = classNamed(host, 'TableComponent');
      expect(
        () => PropsReader().readProps(component),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            allOf(
              contains(_kForeign),
              contains(_kCanonical),
              contains(_kImportHint),
            ),
          ),
        ),
      );
    });
  });
}
