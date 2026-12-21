/// Tests for Step 2 — New API shape validation.
///
/// This file contains focused tests on the NEW API shape where components and
/// functions declare named parameters directly in their build/call methods,
/// rather than using separate @A2uiGenProps classes.
library;

import 'package:a2uigen/src/props_model.dart';
import 'package:a2uigen/src/props_reader.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:test/test.dart';
import 'package:source_gen/source_gen.dart' show InvalidGenerationSourceError;

import 'synthetic_library.dart';

/// The Step 2/Step 1 A2uiGenProp shape with named constructors (.action, .call,
/// .child, .children) as required by the new API. This replaces kCanonicalAnnotationStandIns
/// which has the OLD flat A2uiGenProp without these constructors.
const String kStep2AnnotationStandIns = r'''
class A2uiCodec<T> {
  const A2uiCodec();
  Map<String, Object?> get schema => const <String, Object?>{};
  T? decode(Object? raw, Object? ctx) => null;
  Object? encode(T value, Object? ctx) => null;
  T? get fallback => null;
}

class A2uiGenProps {
  const A2uiGenProps({this.traits, this.codecs = const <A2uiCodec<Object?>>[]});
  final Map<String, Object?>? traits;
  final List<A2uiCodec<Object?>> codecs;
}

class A2uiGenComponent {
  const A2uiGenComponent(this.name, {this.description, this.allowedParents, this.allowedChildren, this.allowAnyChild = false, this.validate});
  final String name;
  final String? description;
  final List<String>? allowedParents;
  final List<String>? allowedChildren;
  final bool allowAnyChild;
  final bool? validate;
}

class A2uiGenFunction {
  const A2uiGenFunction(this.name, {this.returnType, this.description, this.allowedCallers, this.requiresUserActivation, this.traits});
  final String name;
  final Object? returnType;
  final String? description;
  final Object? allowedCallers;
  final bool? requiresUserActivation;
  final Map<String, Object?>? traits;
}

class A2uiGenRef {
  final String _ref;
  const A2uiGenRef.def(this._ref);
  String get ref => _ref;
  static const A2uiGenRef dataBinding = A2uiGenRef.def('common_types.json#/$defs/DataBinding');
  static const A2uiGenRef functionCall = A2uiGenRef.def('common_types.json#/$defs/FunctionCall');
}

class ActionContract {
  const ActionContract({required this.allowEvent, required this.allowFunctionCall});
  final bool allowEvent;
  final bool allowFunctionCall;
  static const ActionContract any = ActionContract(allowEvent: true, allowFunctionCall: true);
  static const ActionContract eventOnly = ActionContract(allowEvent: true, allowFunctionCall: false);
}

class CallContract {
  const CallContract({required this.allowLiteral, required this.allowBinding, required this.allowCall, this.additionalProperties = true});
  final bool allowLiteral;
  final bool allowBinding;
  final bool allowCall;
  final bool additionalProperties;
  static const CallContract callOnly = CallContract(allowLiteral: false, allowBinding: false, allowCall: true, additionalProperties: false);
  static const CallContract literalOrCall = CallContract(allowLiteral: true, allowBinding: false, allowCall: true);
  static const CallContract dynamicValue = CallContract(allowLiteral: true, allowBinding: true, allowCall: true);
  static const CallContract literalOnly = CallContract(allowLiteral: true, allowBinding: false, allowCall: false);
}

sealed class A2uiSchema {
  const A2uiSchema();
  const factory A2uiSchema.ref(A2uiGenRef ref) = A2uiRefSchema;
  const factory A2uiSchema.functionCall(Object spec) = A2uiFunctionCallSchema;
  const factory A2uiSchema.raw(Map<String, Object?> map) = A2uiRawSchema;
  const factory A2uiSchema.oneOf(List<A2uiSchema> alternatives) = A2uiOneOfSchema;
}
class A2uiRefSchema extends A2uiSchema { const A2uiRefSchema(this.ref); final A2uiGenRef ref; }
class A2uiFunctionCallSchema extends A2uiSchema { const A2uiFunctionCallSchema(this.spec); final Object spec; }
class A2uiRawSchema extends A2uiSchema { const A2uiRawSchema(this.map); final Map<String, Object?> map; }
class A2uiOneOfSchema extends A2uiSchema { const A2uiOneOfSchema(this.alternatives); final List<A2uiSchema> alternatives; }

class A2uiWritable<T> {
  const A2uiWritable({required this.value, this.canWrite = false, this.onWrite});
  final T value;
  final bool canWrite;
  final void Function(T value)? onWrite;
  bool write(T newValue) { if (!canWrite || onWrite == null) return false; onWrite!(newValue); return true; }
}

class A2uiGenProp {
  const A2uiGenProp({this.validate, this.codec});
  const A2uiGenProp.action({this.validate, this.codec, this.actionContract, this.variants});
  const A2uiGenProp.call({this.validate, this.codec, this.callContract, this.variants});
  const A2uiGenProp.child({this.validate, this.codec});
  const A2uiGenProp.children({this.validate, this.codec, this.minItems});
  final bool? validate;
  final A2uiCodec<Object?>? codec;
  final ActionContract? actionContract;
  final CallContract? callContract;
  final List<A2uiSchema>? variants;
  final int? minItems;
}
''';

void main() {
  group('Step 2 — Component named parameter signatures', () {
    late PropsReader reader;

    setUp(() {
      reader = PropsReader();
    });

    test('component with all named parameters reads successfully', () async {
      const String hostSource =
          '''
$a2uiBaseStandIns

class BuildContext {}
class Widget {}

abstract class \$TestComponent extends ComponentImplementation {}

@A2uiGenComponent('Test')
class TestComponent extends \$TestComponent {
  TestComponent();
  
  static Widget build({
    required String label,
    int? count = 0,
    bool? enabled,
    required BuildContext context,
  }) => throw UnimplementedError();
}
''';

      final LibraryElement library = await resolveSyntheticLibraryWith(
        <SyntheticFile>[
          const SyntheticFile(
            kA2uiAnnotationCanonicalUri,
            kStep2AnnotationStandIns,
          ),
          const SyntheticFile(
            kA2uiGenNodeCanonicalUri,
            kCanonicalA2uiGenNodeStandIn,
          ),
          const SyntheticFile(
            'package:a2uigen_annotation/a2uigen_annotation.dart',
            kCanonicalAnnotationBarrel,
          ),
          const SyntheticFile(
            kA2uiCoreUri,
            '$kA2uiCoreRefStandIns\n$a2uiBaseStandIns',
          ),
          SyntheticFile(
            'package:test/lib/test.dart',
            hostSource,
            importsCanonicalAnnotations: true,
          ),
        ],
        entryUri: 'package:test/lib/test.dart',
        fullyResolveAllFiles: true,
      );

      final InterfaceElement testClass = classNamed(library, 'TestComponent');
      final PropsModel model = reader.readProps(testClass);

      expect(model.componentName, 'Test');
      expect(
        model.fields.length,
        3,
      ); // label, count, enabled (context is service)

      // Verify fields are correctly classified
      final labelField = model.fields.firstWhere((f) => f.name == 'label');
      expect(labelField.required, isTrue);
      expect(labelField.nullable, isFalse);

      final countField = model.fields.firstWhere((f) => f.name == 'count');
      expect(countField.required, isFalse);
      expect(countField.nullable, isTrue);
      expect(countField.dartDefault, 0);

      final enabledField = model.fields.firstWhere((f) => f.name == 'enabled');
      expect(enabledField.required, isFalse);
      expect(enabledField.nullable, isTrue);
    });

    test('component with A2uiGenNode service injects correctly', () async {
      const String hostSource =
          '''
$a2uiBaseStandIns

class BuildContext {}
class Widget {}

abstract class \$WithNodeComponent extends ComponentImplementation {}

@A2uiGenComponent('WithNode')
class WithNodeComponent extends \$WithNodeComponent {
  WithNodeComponent();
  
  static Widget build({
    required String text,
    required A2uiGenNode node,
    required BuildContext context,
  }) => throw UnimplementedError();
}
''';

      final LibraryElement library = await resolveSyntheticLibraryWith(
        <SyntheticFile>[
          const SyntheticFile(
            kA2uiAnnotationCanonicalUri,
            kStep2AnnotationStandIns,
          ),
          const SyntheticFile(
            kA2uiGenNodeCanonicalUri,
            kCanonicalA2uiGenNodeStandIn,
          ),
          const SyntheticFile(
            'package:a2uigen_annotation/a2uigen_annotation.dart',
            kCanonicalAnnotationBarrel,
          ),
          const SyntheticFile(
            kA2uiCoreUri,
            '$kA2uiCoreRefStandIns\n$a2uiBaseStandIns',
          ),
          SyntheticFile(
            'package:test/lib/test.dart',
            hostSource,
            importsCanonicalAnnotations: true,
          ),
        ],
        entryUri: 'package:test/lib/test.dart',
        fullyResolveAllFiles: true,
      );

      final InterfaceElement withNodeClass = classNamed(
        library,
        'WithNodeComponent',
      );
      final PropsModel model = reader.readProps(withNodeClass);

      // A2uiGenNode should not appear as a field
      final bool hasNodeField = model.fields.any((f) => f.name == 'node');
      expect(hasNodeField, isFalse);

      // Only text should be a field
      expect(model.fields.length, 1);
      expect(model.fields.first.name, 'text');
    });

    test('positional parameters produce clear error message', () async {
      const String hostSource =
          '''
$a2uiBaseStandIns

class BuildContext {}
class Widget {}

abstract class \$PositionalComponent extends ComponentImplementation {}

@A2uiGenComponent('Positional')
class PositionalComponent extends \$PositionalComponent {
  PositionalComponent();
  
  // ERROR: positional parameters
  static Widget build(String label, int count) => throw UnimplementedError();
}
''';

      final LibraryElement library = await resolveSyntheticLibraryWith(
        <SyntheticFile>[
          const SyntheticFile(
            kA2uiAnnotationCanonicalUri,
            kStep2AnnotationStandIns,
          ),
          const SyntheticFile(
            kA2uiGenNodeCanonicalUri,
            kCanonicalA2uiGenNodeStandIn,
          ),
          const SyntheticFile(
            'package:a2uigen_annotation/a2uigen_annotation.dart',
            kCanonicalAnnotationBarrel,
          ),
          const SyntheticFile(
            kA2uiCoreUri,
            '$kA2uiCoreRefStandIns\n$a2uiBaseStandIns',
          ),
          SyntheticFile(
            'package:test/lib/test.dart',
            hostSource,
            importsCanonicalAnnotations: true,
          ),
        ],
        entryUri: 'package:test/lib/test.dart',
        fullyResolveAllFiles: true,
      );

      final InterfaceElement positionalClass = classNamed(
        library,
        'PositionalComponent',
      );

      expect(
        () => reader.readProps(positionalClass),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (e) => e.message,
            'message',
            allOf(
              contains('named'),
              anyOf(contains('Positional'), contains('build')),
            ),
          ),
        ),
      );
    });
  });

  group('Step 2 — Function named parameter signatures', () {
    late PropsReader reader;

    setUp(() {
      reader = PropsReader();
    });

    test('function with all named parameters reads successfully', () async {
      const String hostSource =
          '''
$a2uiBaseStandIns

class BuildContext {}
class Widget {}
class DataContext {}

abstract class \$TestFunction extends FunctionImplementation {}

@A2uiGenFunction('test')
class TestFunction extends \$TestFunction {
  TestFunction();
  
  static String call({
    required String input,
    int? multiplier = 1,
    required DataContext dataContext,
  }) => input;
}
''';

      final LibraryElement library = await resolveSyntheticLibraryWith(
        <SyntheticFile>[
          const SyntheticFile(
            kA2uiAnnotationCanonicalUri,
            kStep2AnnotationStandIns,
          ),
          const SyntheticFile(
            kA2uiGenNodeCanonicalUri,
            kCanonicalA2uiGenNodeStandIn,
          ),
          const SyntheticFile(
            'package:a2uigen_annotation/a2uigen_annotation.dart',
            kCanonicalAnnotationBarrel,
          ),
          const SyntheticFile(
            kA2uiCoreUri,
            '$kA2uiCoreRefStandIns\n$a2uiBaseStandIns',
          ),
          SyntheticFile(
            'package:test/lib/test.dart',
            hostSource,
            importsCanonicalAnnotations: true,
          ),
        ],
        entryUri: 'package:test/lib/test.dart',
        fullyResolveAllFiles: true,
      );

      final InterfaceElement testFnClass = classNamed(library, 'TestFunction');
      final FunctionModel model = reader.readFunction(testFnClass);

      expect(model.functionName, 'test');
      expect(model.bodyName, 'call');
      expect(
        model.fields.length,
        2,
      ); // input, multiplier (dataContext is service)

      final inputField = model.fields.firstWhere((f) => f.name == 'input');
      expect(inputField.required, isTrue);

      final multiplierField = model.fields.firstWhere(
        (f) => f.name == 'multiplier',
      );
      expect(multiplierField.required, isFalse);
      expect(multiplierField.dartDefault, 1);
    });

    test('function positional parameters produce clear error', () async {
      const String hostSource =
          '''
$a2uiBaseStandIns

class BuildContext {}
class Widget {}
class DataContext {}

abstract class \$BadFn extends FunctionImplementation {}

@A2uiGenFunction('bad')
class BadFn extends \$BadFn {
  BadFn();
  
  // ERROR: positional parameters
  static void call(String msg, DataContext ctx) {}
}
''';

      final LibraryElement library = await resolveSyntheticLibraryWith(
        <SyntheticFile>[
          const SyntheticFile(
            kA2uiAnnotationCanonicalUri,
            kStep2AnnotationStandIns,
          ),
          const SyntheticFile(
            kA2uiGenNodeCanonicalUri,
            kCanonicalA2uiGenNodeStandIn,
          ),
          const SyntheticFile(
            'package:a2uigen_annotation/a2uigen_annotation.dart',
            kCanonicalAnnotationBarrel,
          ),
          const SyntheticFile(
            kA2uiCoreUri,
            '$kA2uiCoreRefStandIns\n$a2uiBaseStandIns',
          ),
          SyntheticFile(
            'package:test/lib/test.dart',
            hostSource,
            importsCanonicalAnnotations: true,
          ),
        ],
        entryUri: 'package:test/lib/test.dart',
        fullyResolveAllFiles: true,
      );

      final InterfaceElement badFnClass = classNamed(library, 'BadFn');

      expect(
        () => reader.readFunction(badFnClass),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (e) => e.message,
            'message',
            contains('named'),
          ),
        ),
      );
    });
  });

  group('Step 2 — Writable property handling', () {
    late PropsReader reader;

    setUp(() {
      reader = PropsReader();
    });

    test('A2uiWritable<T> creates writable field kind', () async {
      const String hostSource =
          '''
$a2uiBaseStandIns

class BuildContext {}
class Widget {}

/// The generic writable binding type.
class A2uiWritable<T> {
  const A2uiWritable({required this.value, this.canWrite = false, this.onWrite});
  final T value;
  final bool canWrite;
  final void Function(T value)? onWrite;
  bool write(T newValue) {
    if (!canWrite || onWrite == null) return false;
    onWrite!(newValue);
    return true;
  }
}

abstract class \$WritableTestComponent extends ComponentImplementation {}

@A2uiGenComponent('WritableTest')
class WritableTestComponent extends \$WritableTestComponent {
  WritableTestComponent();
  
  static Widget build({
    required A2uiWritable<String> query,
    required BuildContext context,
  }) => throw UnimplementedError();
}
''';

      final LibraryElement library = await resolveSyntheticLibraryWith(
        <SyntheticFile>[
          const SyntheticFile(
            kA2uiAnnotationCanonicalUri,
            kStep2AnnotationStandIns,
          ),
          const SyntheticFile(
            kA2uiGenNodeCanonicalUri,
            kCanonicalA2uiGenNodeStandIn,
          ),
          const SyntheticFile(
            'package:a2uigen_annotation/a2uigen_annotation.dart',
            kCanonicalAnnotationBarrel,
          ),
          const SyntheticFile(
            kA2uiCoreUri,
            '$kA2uiCoreRefStandIns\n$a2uiBaseStandIns',
          ),
          SyntheticFile(
            'package:test/lib/test.dart',
            hostSource,
            importsCanonicalAnnotations: true,
          ),
        ],
        entryUri: 'package:test/lib/test.dart',
        fullyResolveAllFiles: true,
      );

      final InterfaceElement writableClass = classNamed(
        library,
        'WritableTestComponent',
      );
      final PropsModel model = reader.readProps(writableClass);

      final queryField = model.fields.firstWhere((f) => f.name == 'query');
      expect(queryField.kind, PropFieldKind.writable);
      expect(model.hasWritable, isTrue);
    });

    test('nullable A2uiWritable<T>? marks optional binding', () async {
      const String hostSource =
          '''
$a2uiBaseStandIns

class BuildContext {}
class Widget {}

/// The generic writable binding type.
class A2uiWritable<T> {
  const A2uiWritable({required this.value, this.canWrite = false, this.onWrite});
  final T value;
  final bool canWrite;
  final void Function(T value)? onWrite;
  bool write(T newValue) {
    if (!canWrite || onWrite == null) return false;
    onWrite!(newValue);
    return true;
  }
}

abstract class \$OptionalWritableComponent extends ComponentImplementation {}

@A2uiGenComponent('OptionalWritable')
class OptionalWritableComponent extends \$OptionalWritableComponent {
  OptionalWritableComponent();
  
  static Widget build({
    A2uiWritable<String>? maybeQuery,
    required BuildContext context,
  }) => throw UnimplementedError();
}
''';

      final LibraryElement library = await resolveSyntheticLibraryWith(
        <SyntheticFile>[
          const SyntheticFile(
            kA2uiAnnotationCanonicalUri,
            kStep2AnnotationStandIns,
          ),
          const SyntheticFile(
            kA2uiGenNodeCanonicalUri,
            kCanonicalA2uiGenNodeStandIn,
          ),
          const SyntheticFile(
            'package:a2uigen_annotation/a2uigen_annotation.dart',
            kCanonicalAnnotationBarrel,
          ),
          const SyntheticFile(
            kA2uiCoreUri,
            '$kA2uiCoreRefStandIns\n$a2uiBaseStandIns',
          ),
          SyntheticFile(
            'package:test/lib/test.dart',
            hostSource,
            importsCanonicalAnnotations: true,
          ),
        ],
        entryUri: 'package:test/lib/test.dart',
        fullyResolveAllFiles: true,
      );

      final InterfaceElement optionalClass = classNamed(
        library,
        'OptionalWritableComponent',
      );
      final PropsModel model = reader.readProps(optionalClass);

      final queryField = model.fields.firstWhere((f) => f.name == 'maybeQuery');
      expect(queryField.kind, PropFieldKind.writable);
      expect(queryField.nullable, isTrue);
    });
  });

  group('Step 2 — Service injection diagnostics', () {
    late PropsReader reader;

    setUp(() {
      reader = PropsReader();
    });

    test('duplicate BuildContext injection fails with clear message', () async {
      const String hostSource =
          '''
$a2uiBaseStandIns

class BuildContext {}
class Widget {}

abstract class \$DupCtxComponent extends ComponentImplementation {}

@A2uiGenComponent('DupCtx')
class DupCtxComponent extends \$DupCtxComponent {
  DupCtxComponent();
  
  static Widget build({
    required BuildContext context,
    required BuildContext otherCtx,
  }) => throw UnimplementedError();
}
''';

      final LibraryElement library = await resolveSyntheticLibraryWith(
        <SyntheticFile>[
          const SyntheticFile(
            kA2uiAnnotationCanonicalUri,
            kStep2AnnotationStandIns,
          ),
          const SyntheticFile(
            kA2uiGenNodeCanonicalUri,
            kCanonicalA2uiGenNodeStandIn,
          ),
          const SyntheticFile(
            'package:a2uigen_annotation/a2uigen_annotation.dart',
            kCanonicalAnnotationBarrel,
          ),
          const SyntheticFile(
            kA2uiCoreUri,
            '$kA2uiCoreRefStandIns\n$a2uiBaseStandIns',
          ),
          SyntheticFile(
            'package:test/lib/test.dart',
            hostSource,
            importsCanonicalAnnotations: true,
          ),
        ],
        entryUri: 'package:test/lib/test.dart',
        fullyResolveAllFiles: true,
      );

      final InterfaceElement dupClass = classNamed(library, 'DupCtxComponent');

      expect(
        () => reader.readProps(dupClass),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (e) => e.message,
            'message',
            anyOf(
              contains('duplicate'),
              contains('Duplicate'),
              contains('multiple'),
            ),
          ),
        ),
      );
    });

    test('unsupported service type fails with clear message', () async {
      const String hostSource =
          '''
$a2uiBaseStandIns

class BuildContext {}
class Widget {}
class MyService {}

abstract class \$UnsupportedSvcComponent extends ComponentImplementation {}

@A2uiGenComponent('UnsupportedSvc')
class UnsupportedSvcComponent extends \$UnsupportedSvcComponent {
  UnsupportedSvcComponent();
  
  static Widget build({
    required MyService svc,
  }) => throw UnimplementedError();
}
''';

      final LibraryElement library = await resolveSyntheticLibraryWith(
        <SyntheticFile>[
          const SyntheticFile(
            kA2uiAnnotationCanonicalUri,
            kStep2AnnotationStandIns,
          ),
          const SyntheticFile(
            kA2uiGenNodeCanonicalUri,
            kCanonicalA2uiGenNodeStandIn,
          ),
          const SyntheticFile(
            'package:a2uigen_annotation/a2uigen_annotation.dart',
            kCanonicalAnnotationBarrel,
          ),
          const SyntheticFile(
            kA2uiCoreUri,
            '$kA2uiCoreRefStandIns\n$a2uiBaseStandIns',
          ),
          SyntheticFile(
            'package:test/lib/test.dart',
            hostSource,
            importsCanonicalAnnotations: true,
          ),
        ],
        entryUri: 'package:test/lib/test.dart',
        fullyResolveAllFiles: true,
      );

      final InterfaceElement unsupClass = classNamed(
        library,
        'UnsupportedSvcComponent',
      );

      expect(
        () => reader.readProps(unsupClass),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (e) => e.message,
            'message',
            anyOf(
              contains('unsupported'),
              contains('Unsupported'),
              contains('unknown'),
            ),
          ),
        ),
      );
    });
  });
}
