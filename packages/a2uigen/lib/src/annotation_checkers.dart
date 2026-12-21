/// The canonical-URI [TypeChecker]s the generator recognizes its annotation
/// surface through — one per marker class `package:a2uigen_annotation` declares,
/// spelled with [TypeChecker.fromUrl] against the CANONICAL declaring URI
/// (`package:a2uigen_annotation/src/annotations.dart#<Marker>`), never the barrel
/// and never by declared class name. A same-named annotation from a FOREIGN
/// library is rejected, not silently accepted.
///
/// Recognition is always a checker call on the annotation's *type*. The
/// constant read is two-route: `computeConstantValue()` first, and the
/// declaration-AST fold ONLY when the URL checker matched but the constant is
/// unresolvable.
///
/// When an annotation class cannot be resolved at all (missing import, bad
/// pubspec), [assertNoUnresolvedA2uiAnnotations] fails the build with the
/// import-naming [InvalidGenerationSourceError].
library;

import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/constant/value.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/diagnostic/diagnostic.dart';
import 'package:source_gen/source_gen.dart';

/// The canonical declaring URI every marker below lives under.
const String kA2uiAnnotationUri =
    'package:a2uigen_annotation/src/annotations.dart';

/// The markers the generator recognizes, in the order the pipeline reads them.
/// The old role markers (`A2uiGenWritable/Child/ChildList/Action`) were removed
/// in the carrier hard switch; they are detected separately for migration errors.
enum A2uiMarker {
  a2uiGenProps('A2uiGenProps'),
  a2uiGenProp('A2uiGenProp'),
  a2uiGenComponent('A2uiGenComponent'),
  a2uiGenFunction('A2uiGenFunction'),
  a2uiGenCatalog('A2uiGenCatalog'),
  a2uiGenRef('A2uiGenRef'),
  componentSpec('ComponentSpec'),
  functionSpec('FunctionSpec');

  const A2uiMarker(this.markerName);

  /// The published class name of the marker.
  final String markerName;

  /// The marker whose published class name is [name], or null.
  static A2uiMarker? byName(String name) {
    for (final A2uiMarker marker in values) {
      if (marker.markerName == name) return marker;
    }
    return null;
  }
}

/// The marker names in pipeline-read order.
List<A2uiMarker> get kA2uiMarkers => A2uiMarker.values;

/// The bare field markers whose folded constant nobody reads — for these, the
/// declaration AST stays authoritative beside a checker match (see
/// `annotation_reader.dart`'s `hasAnnotationAst`). Empty after the carrier hard
/// switch removed the old role markers.
const List<A2uiMarker> kA2uiBareMarkers = <A2uiMarker>[];

/// Old role markers removed by the carrier hard switch. Kept only so the reader
/// can emit migration guidance (including when the class is gone/unresolved).
const Set<String> kRemovedMarkerNames = <String>{
  'A2uiGenWritable',
  'A2uiGenChild',
  'A2uiGenChildList',
  'A2uiGenAction',
};

/// The markers whose presence on an element the pipeline reads, and which
/// therefore must come from `package:a2uigen_annotation`.
const List<A2uiMarker> kA2uiReadMarkers = <A2uiMarker>[
  A2uiMarker.a2uiGenProps,
  A2uiMarker.a2uiGenProp,
  A2uiMarker.a2uiGenComponent,
  A2uiMarker.a2uiGenFunction,
  A2uiMarker.a2uiGenCatalog,
  A2uiMarker.a2uiGenRef,
  A2uiMarker.componentSpec,
  A2uiMarker.functionSpec,
];

/// All A2UI-related marker names (current + removed) — used for "is this
/// spelled like an A2UI marker" gating.
Set<String> get kAllA2uiMarkerNames => <String>{
  for (final A2uiMarker marker in kA2uiReadMarkers) marker.markerName,
  ...kRemovedMarkerNames,
};

/// The `@A2uiGenProps` marker: the props/args class the schema is read from.
const TypeChecker a2uiPropsChecker = TypeChecker.fromUrl(
  'package:a2uigen_annotation/src/annotations.dart#A2uiGenProps',
);

/// The `@A2uiGenProp` marker: one property's schema data.
const TypeChecker a2uiPropChecker = TypeChecker.fromUrl(
  'package:a2uigen_annotation/src/annotations.dart#A2uiGenProp',
);

/// The `@A2uiGenComponent` marker: the implementation class of one component.
const TypeChecker a2uiComponentChecker = TypeChecker.fromUrl(
  'package:a2uigen_annotation/src/annotations.dart#A2uiGenComponent',
);

/// The `@A2uiGenFunction` marker: the implementation class of one catalog
/// function.
const TypeChecker a2uiFunctionChecker = TypeChecker.fromUrl(
  'package:a2uigen_annotation/src/annotations.dart#A2uiGenFunction',
);

/// The `@A2uiGenCatalog` marker: a hand-written catalog definition.
const TypeChecker a2uiCatalogChecker = TypeChecker.fromUrl(
  'package:a2uigen_annotation/src/annotations.dart#A2uiGenCatalog',
);

/// The `@A2uiGenWritable` field marker.
const TypeChecker a2uiWritableChecker = TypeChecker.fromUrl(
  'package:a2uigen_annotation/src/annotations.dart#A2uiGenWritable',
);

/// The `@A2uiGenChild` field marker.
const TypeChecker a2uiChildChecker = TypeChecker.fromUrl(
  'package:a2uigen_annotation/src/annotations.dart#A2uiGenChild',
);

/// The `@A2uiGenChildList` field marker.
const TypeChecker a2uiChildListChecker = TypeChecker.fromUrl(
  'package:a2uigen_annotation/src/annotations.dart#A2uiGenChildList',
);

/// The `@A2uiGenAction` field marker.
const TypeChecker a2uiActionChecker = TypeChecker.fromUrl(
  'package:a2uigen_annotation/src/annotations.dart#A2uiGenAction',
);

/// The `A2uiGenRef` carrier the typed `@A2uiGenProp(oneOf:)` / `anyOf:` keys hold.
const TypeChecker a2uiRefChecker = TypeChecker.fromUrl(
  'package:a2uigen_annotation/src/annotations.dart#A2uiGenRef',
);

/// The `ComponentSpec` const data carrier a generated component base declares
/// as its `static const spec`.
const TypeChecker componentSpecChecker = TypeChecker.fromUrl(
  'package:a2uigen_annotation/src/annotations.dart#ComponentSpec',
);

/// The `FunctionSpec` const data carrier a generated function base declares as
/// its `static const spec`.
const TypeChecker functionSpecChecker = TypeChecker.fromUrl(
  'package:a2uigen_annotation/src/annotations.dart#FunctionSpec',
);

/// The declared name of the `A2uiGenNode` wrapper a component builder receives
/// as its second positional parameter. The host app declares it, not
/// `package:a2uigen_annotation`, so it is recognized by name, as `DataContext`
/// and `BuildContext` are.
const String a2uiNodeClassName = 'A2uiGenNode';

/// The `A2uiCodec<T>` base class — the contract every codec implements.
const TypeChecker a2uiCodecChecker = TypeChecker.fromUrl(
  'package:a2uigen_annotation/src/codec.dart#A2uiCodec',
);

/// The `A2uiExactCodec<T>` wrapper (schema used verbatim, delegates to inner).
const TypeChecker a2uiExactCodecChecker = TypeChecker.fromUrl(
  'package:a2uigen_annotation/src/codecs.dart#A2uiExactCodec',
);

/// The `A2uiConstrainedCodec<T>` wrapper (merges traits over inner schema).
const TypeChecker a2uiConstrainedCodecChecker = TypeChecker.fromUrl(
  'package:a2uigen_annotation/src/codecs.dart#A2uiConstrainedCodec',
);

/// The `A2uiRawCodec` leaf codec for `Object?` with an explicit schema.
const TypeChecker a2uiRawCodecChecker = TypeChecker.fromUrl(
  'package:a2uigen_annotation/src/codecs.dart#A2uiRawCodec',
);

/// The checker for the marker class named [marker].
TypeChecker a2uiCheckerForMarker(A2uiMarker marker) => switch (marker) {
  A2uiMarker.a2uiGenProps => a2uiPropsChecker,
  A2uiMarker.a2uiGenProp => a2uiPropChecker,
  A2uiMarker.a2uiGenComponent => a2uiComponentChecker,
  A2uiMarker.a2uiGenFunction => a2uiFunctionChecker,
  A2uiMarker.a2uiGenCatalog => a2uiCatalogChecker,
  A2uiMarker.a2uiGenRef => a2uiRefChecker,
  A2uiMarker.componentSpec => componentSpecChecker,
  A2uiMarker.functionSpec => functionSpecChecker,
};

/// The checker for the marker class named [marker], or null when [marker] is
/// not one of the recognized markers.
TypeChecker? a2uiCheckerFor(String marker) {
  final A2uiMarker? m = A2uiMarker.byName(marker);
  return m == null ? null : a2uiCheckerForMarker(m);
}

/// The checker for a removed role marker, or null. Used only for migration
/// diagnostics (tombstone-resolved case).
TypeChecker? removedMarkerCheckerFor(String marker) => switch (marker) {
  'A2uiGenWritable' => a2uiWritableChecker,
  'A2uiGenChild' => a2uiChildChecker,
  'A2uiGenChildList' => a2uiChildListChecker,
  'A2uiGenAction' => a2uiActionChecker,
  _ => null,
};

/// The marker names (by published class name) [element] carries whose
/// annotation type the canonical checker accepts. An annotation whose class does
/// not resolve contributes nothing here — [unresolvedA2uiAnnotationNames]
/// reports those.
Set<A2uiMarker> matchedA2uiMarkers(Element element) {
  final Set<A2uiMarker> matched = <A2uiMarker>{};
  for (final ElementAnnotation meta in element.metadata.annotations) {
    final InterfaceElement? klass = annotationClassOf(meta);
    if (klass == null) continue;
    for (final A2uiMarker marker in A2uiMarker.values) {
      if (a2uiCheckerForMarker(marker).isExactly(klass)) {
        matched.add(marker);
      }
    }
  }
  return matched;
}

/// The names of [element]'s annotations whose class the analyzer could not
/// resolve at all (a missing import or an unresolvable dependency, not merely an
/// unfoldable constant).
List<String> unresolvedA2uiAnnotationNames(Element element) {
  final List<String> names = <String>[];
  for (final ElementAnnotation meta in element.metadata.annotations) {
    if (meta.element != null) continue;
    if (meta.computeConstantValue() != null) continue;
    final List<Diagnostic>? errors = meta.constantEvaluationErrors;
    if (errors == null || errors.isEmpty) continue;
    final String? name = _writtenAnnotationName(element, meta);
    if (name != null && A2uiMarker.byName(name) != null) {
      final A2uiMarker marker = A2uiMarker.byName(name)!;
      if (kA2uiReadMarkers.contains(marker)) names.add(name);
    }
  }
  return names;
}

/// Fails the build when [element] carries an A2UI-marker-named annotation the
/// analyzer cannot resolve at all (missing import, bad pubspec). Without this
/// the pipeline would silently skip the element.
void assertNoUnresolvedA2uiAnnotations(Element element) {
  for (final String marker in unresolvedA2uiAnnotationNames(element)) {
    throw foreignA2uiAnnotationError(marker, null, element);
  }
}

/// Whether [element] carries an A2UI-marker-named annotation whose declaring URI
/// is neither canonical nor resolvable — the foreign-annotation case the build
/// must fail for. Only the markers the pipeline reads off an element are
/// checked; `A2uiGenRef`, `ComponentSpec` and `FunctionSpec` are recognized
/// structurally by declared type (see `const_eval.dart`).
bool hasForeignA2uiAnnotation(Element element) =>
    _foreignA2uiAnnotation(element) != null;

/// The `(marker, foreign URI)` of the first A2UI-marker-named annotation on
/// [element] declared under a FOREIGN library, or null when every such
/// annotation is canonical or unresolvable ([unresolvedA2uiAnnotationNames]
/// owns the unresolvable case). The declaring URI comes from the element model,
/// never from the written name.
(String, String)? _foreignA2uiAnnotation(Element element) {
  for (final ElementAnnotation meta in element.metadata.annotations) {
    final InterfaceElement? klass = annotationClassOf(meta);
    if (klass == null) continue;
    final String? name = klass.name;
    final A2uiMarker? marker = name == null ? null : A2uiMarker.byName(name);
    if (marker == null || !kA2uiReadMarkers.contains(marker)) continue;
    // A canonical declaration is accepted by its own checker; anything else
    // with the same name is foreign.
    if (a2uiCheckerForMarker(marker).isExactly(klass)) continue;
    final String uri = klass.library.uri.toString();
    // A declaring library that is not a resolved `package:` at all (the
    // analyzer's `synthetic:` scheme, or a test harness's temp path) is the
    // stand-in case: the checker / AST routes own the element.
    if (!uri.startsWith('package:')) continue;
    return (name!, uri);
  }
  return null;
}

/// The [InvalidGenerationSourceError] for an element carrying an A2UI marker
/// annotation that does not come from `package:a2uigen_annotation`. The texts are
/// pinned by the contract tests; do not reword.
InvalidGenerationSourceError foreignA2uiAnnotationError(
  String marker,
  String? foreignUri,
  Element element,
) {
  final String found = foreignUri == null
      ? 'The annotation "@$marker" on "${element.name}" does not resolve'
      : 'The annotation "@$marker" on "${element.name}" resolves to '
            '"$foreignUri"';
  return InvalidGenerationSourceError(
    '$found, which is not the A2UI annotation URI '
    '"$kA2uiAnnotationUri". An annotation class must be the one '
    'package:a2uigen_annotation declares — a same-named class in another '
    'library is not recognized. did you import '
    '`package:a2uigen_annotation`?',
    element: element,
  );
}

/// Fails the build when [element] carries a same-named A2UI annotation from a
/// FOREIGN library, or an unresolvable annotation class; returns otherwise.
/// The single entry point the readers call before reading an element's
/// annotations.
void rejectForeignA2uiAnnotations(Element element) {
  final (String marker, String foreignUri)? foreign = _foreignA2uiAnnotation(
    element,
  );
  if (foreign != null) {
    throw foreignA2uiAnnotationError(foreign.$1, foreign.$2, element);
  }
  assertNoUnresolvedA2uiAnnotations(element);
}

/// The class an [annotation]'s *computed value* is an instance of — the
/// annotation type, which carries the declaring library's URI — but ONLY when
/// the constant actually computed (the element model's *value* route).
///
/// Null means either "the constant did not fold" (a non-`const` annotation:
/// [annotationClassOf] still names it, and the AST fold owns the arguments) or
/// "genuinely unresolved" ([annotationClassOf] is null too, and
/// [unresolvedA2uiAnnotationNames] reports it). Callers must treat the two the
/// same; this deliberately does not fall back to the element's class.
InterfaceElement? annotationTypeClassOf(ElementAnnotation annotation) {
  final DartObject? value = annotation.computeConstantValue();
  if (value?.type case final InterfaceType type) return type.element;
  // Constant unfolded: the annotation's own element is the (possibly non-const)
  // constructor — that is NOT evidence the class is unresolvable.
  if (annotation.element != null) return null;
  // Genuinely unresolved: the element model has nothing to name, and neither
  // route resolves the class.
  return null;
}

/// Whether [element] carries an `@[marker]` the canonical checker for that
/// marker accepts — recognition through the element model on each of its
/// routes:
///
/// * the **element route** ([annotationClassOf]): the annotation resolves to
///   the marker class's constructor, whether or not its constant folds;
/// * the **resolved declaration AST route**
///   (`AnnotationReader.resolvedAnnotationClassOf`): the resolved tree's
///   annotation node names the constructor even where the element getter
///   comes back empty (a library handed back by a parsed-result session), and
/// * the **value route** ([annotationTypeClassOf]): the computed value's
///   declared type names the marker class, which it does even when the
///   annotation's own element failed to resolve.
///
/// Any route deciding is enough. A same-named class from a FOREIGN library is
/// accepted by NEITHER route — the checker compares declaring URIs — and the
/// caller's foreign gate fails the build for it. The purely unresolvable case is
/// [unresolvedA2uiAnnotationNames]'s to report, and the declaration-AST fold
/// (`annotation_reader.dart`'s `hasAnnotationAst`) is the second half of the
/// read when the checker matched but the constant cannot be computed.
bool carriesA2uiMarker(Element element, A2uiMarker marker) {
  final TypeChecker checker = a2uiCheckerForMarker(marker);
  final List<ElementAnnotation> annotations = element.metadata.annotations;
  for (int i = 0; i < annotations.length; i++) {
    final ElementAnnotation meta = annotations[i];
    // The element route: the annotation resolves to the marker class's
    // constructor.
    final Element? resolved = annotationClassOf(meta);
    if (resolved != null && checker.isExactly(resolved)) return true;
    // The value route: the computed value's declared type names the class.
    final InterfaceElement? klass = annotationTypeClassOf(meta);
    if (klass != null && checker.isExactly(klass)) return true;
  }
  return false;
}

/// String-name convenience wrapper for [carriesA2uiMarker].
bool carriesA2uiMarkerNamed(Element element, String markerName) {
  final A2uiMarker? marker = A2uiMarker.byName(markerName);
  if (marker == null) return false;
  return carriesA2uiMarker(element, marker);
}

/// The class an [annotation] resolves to: the annotation is `@Foo(...)`, so it
/// resolves to `Foo`'s constructor, whose enclosing element is the class.
/// Accepts either the class itself or its constructor. Null when the annotation
/// class does not resolve at all.
InterfaceElement? annotationClassOf(ElementAnnotation annotation) {
  final Element? element = annotation.element;
  return switch (element) {
    final ConstructorElement constructor => constructor.enclosingElement,
    final InterfaceElement instance => instance,
    _ => null,
  };
}

/// The written name of [annotation] on [element], read from the parsed
/// declaration AST (the element model has none for an unresolved annotation).
/// Used only to name the marker in the import-naming failure.
String? _writtenAnnotationName(Element element, ElementAnnotation annotation) {
  final List<ElementAnnotation> annotations = element.metadata.annotations;
  final int index = annotations.indexOf(annotation);
  if (index < 0) return null;
  try {
    final SomeParsedLibraryResult result = element.session!
        .getParsedLibraryByElement(element.library!);
    if (result is! ParsedLibraryResult) return null;
    final FragmentDeclarationResult? declaration = result
        .getFragmentDeclaration(element.firstFragment);
    final NodeList<Annotation>? metadata = switch (declaration?.node) {
      final ClassDeclaration declaration => declaration.metadata,
      final EnumDeclaration declaration => declaration.metadata,
      final FunctionDeclaration declaration => declaration.metadata,
      final FormalParameter parameter => parameter.metadata,
      _ => null,
    };
    if (metadata == null || index >= metadata.length) return null;
    return metadata[index].name.name;
  } on Object {
    return null;
  }
}
