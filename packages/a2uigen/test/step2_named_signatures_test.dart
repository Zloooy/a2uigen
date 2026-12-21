/// Tests for Step 2 — direct named component/function signatures.
///
/// This step changes the generator to read/emit the new class-plus-named-method
/// API where:
/// - Components are `@A2uiGenComponent` classes with generated typed specs; their
///   `build` method declares named props and only the services it needs.
/// - Functions are `@A2uiGenFunction` classes with generated typed specs; their
///   `call` method declares named args and only the services it needs.
/// - All build/call parameters are named (no positional).
/// - Services are injected by declared type: BuildContext, A2uiGenNode for components;
///   DataContext for functions.
/// - Writable properties use `A2uiWritable<T>` type directly (not annotation carrier).
/// - Requiredness is read from Dart's `required` modifier only.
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
  group('Step 2 — Named parameter signatures', () {
    test('component build method uses named parameters', () async {
      // Test fixture: component with named parameters in build method
      const String hostSource =
          '''
import 'package:a2ui_core/a2ui_core.dart';

$a2uiBaseStandIns

class BuildContext {}
class Widget {}

/// The generic writable binding type.
class A2uiWritable<T> {
  const A2uiWritable({required this.value, this.canWrite = false});
  final T value;
  final bool canWrite;
}

abstract class \$ButtonComponent extends ComponentImplementation {}

@A2uiGenComponent('Button')
class ButtonComponent extends \$ButtonComponent {
  ButtonComponent();
  
  static Widget build({
    required String label,
    @A2uiGenProp.action() NodeAction? onPress,
    required A2uiWritable<String> value,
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
            '$kA2uiCoreRefStandIns\ntypedef NodeAction = void Function([Object? options]);\n$a2uiBaseStandIns',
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

      final PropsReader reader = PropsReader();
      final InterfaceElement buttonClass = classNamed(
        library,
        'ButtonComponent',
      );

      // Should successfully read the component
      final PropsModel model = reader.readProps(buttonClass);

      expect(model.componentName, 'Button');
      expect(model.builderName, 'build');
      expect(model.fields.length, greaterThan(0));
    });

    test('function call method uses named parameters', () async {
      // Test fixture: function with named parameters in call method
      const String hostSource =
          '''
$a2uiBaseStandIns

class BuildContext {}
class Widget {}
class DataContext {}

abstract class \$FormatPriceFunction extends FunctionImplementation {}

@A2uiGenFunction('formatPrice')
class FormatPriceFunction extends \$FormatPriceFunction {
  FormatPriceFunction();
  
  static String call({
    required num amount,
    required DataContext dataContext,
  }) => amount.toString();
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

      final PropsReader reader = PropsReader();
      final InterfaceElement formatPriceClass = classNamed(
        library,
        'FormatPriceFunction',
      );

      // Should successfully read the function
      final FunctionModel model = reader.readFunction(formatPriceClass);

      expect(model.functionName, 'formatPrice');
      expect(model.bodyName, 'call');
      expect(model.fields.length, greaterThan(0));
    });

    test('positional parameters are rejected', () async {
      // Test fixture: component with positional parameters (should fail)
      const String hostSource =
          '''
$a2uiBaseStandIns

class BuildContext {}
class Widget {}

abstract class \$BadComponent extends ComponentImplementation {}

@A2uiGenComponent('Bad')
class BadComponent extends \$BadComponent {
  BadComponent();
  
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

      final PropsReader reader = PropsReader();
      final InterfaceElement badClass = classNamed(library, 'BadComponent');

      expect(
        () => reader.readProps(badClass),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (e) => e.message,
            'message',
            contains('named'),
          ),
        ),
      );
    });

    test('duplicate service injection is rejected', () async {
      // Test fixture: component with duplicate BuildContext (should fail)
      const String hostSource =
          '''
$a2uiBaseStandIns

class BuildContext {}
class Widget {}

abstract class \$DupServiceComponent extends ComponentImplementation {}

@A2uiGenComponent('DupService')
class DupServiceComponent extends \$DupServiceComponent {
  DupServiceComponent();
  
  static Widget build({
    required BuildContext context,
    required BuildContext anotherContext,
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

      final PropsReader reader = PropsReader();
      final InterfaceElement dupClass = classNamed(
        library,
        'DupServiceComponent',
      );

      expect(
        () => reader.readProps(dupClass),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (e) => e.message,
            'message',
            anyOf(contains('duplicate'), contains('Duplicate')),
          ),
        ),
      );
    });

    test('unsupported service type is rejected', () async {
      // Test fixture: component with unsupported service type (should fail)
      const String hostSource =
          '''
$a2uiBaseStandIns

class BuildContext {}
class Widget {}
class UnsupportedService {}

abstract class \$BadServiceComponent extends ComponentImplementation {}

@A2uiGenComponent('BadService')
class BadServiceComponent extends \$BadServiceComponent {
  BadServiceComponent();
  
  static Widget build({
    required UnsupportedService service,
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

      final PropsReader reader = PropsReader();
      final InterfaceElement badServiceClass = classNamed(
        library,
        'BadServiceComponent',
      );

      expect(
        () => reader.readProps(badServiceClass),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (e) => e.message,
            'message',
            anyOf(contains('unsupported'), contains('Unsupported')),
          ),
        ),
      );
    });

    test('writable property uses A2uiWritable<T> type', () async {
      // Test fixture: component with A2uiWritable<T> property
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

abstract class \$WritableComponent extends ComponentImplementation {}

@A2uiGenComponent('Writable')
class WritableComponent extends \$WritableComponent {
  WritableComponent();
  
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

      final PropsReader reader = PropsReader();
      final InterfaceElement writableClass = classNamed(
        library,
        'WritableComponent',
      );

      final PropsModel model = reader.readProps(writableClass);

      // Find the writable field
      final PropFieldEntry? queryField = model.fields.firstWhereOrNull(
        (f) => f.name == 'query',
      );
      expect(queryField, isNotNull);
      expect(queryField!.kind, PropFieldKind.writable);
    });

    test('nullable A2uiWritable<T>? means optional binding', () async {
      // Test fixture: component with nullable A2uiWritable<T>?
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
    A2uiWritable<String>? optionalQuery,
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

      final PropsReader reader = PropsReader();
      final InterfaceElement optionalClass = classNamed(
        library,
        'OptionalWritableComponent',
      );

      final PropsModel model = reader.readProps(optionalClass);

      // Find the optional writable field
      final PropFieldEntry? queryField = model.fields.firstWhereOrNull(
        (f) => f.name == 'optionalQuery',
      );
      expect(queryField, isNotNull);
      expect(queryField!.nullable, isTrue);
    });
  });

  group('Step 2 — Service injection', () {
    test('BuildContext is injected for components', () async {
      const String hostSource =
          '''
$a2uiBaseStandIns

class BuildContext {}
class Widget {}

abstract class \$WithContextComponent extends ComponentImplementation {}

@A2uiGenComponent('WithContext')
class WithContextComponent extends \$WithContextComponent {
  WithContextComponent();
  
  static Widget build({
    required BuildContext context,
    required String label,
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

      final PropsReader reader = PropsReader();
      final InterfaceElement contextClass = classNamed(
        library,
        'WithContextComponent',
      );

      final PropsModel model = reader.readProps(contextClass);

      // BuildContext should not appear as a field
      final bool hasContextField = model.fields.any((f) => f.name == 'context');
      expect(hasContextField, isFalse);
    });

    test('DataContext is injected for functions', () async {
      const String hostSource =
          '''
$a2uiBaseStandIns

class BuildContext {}
class Widget {}
class DataContext {}

abstract class \$WithDataContextFunction extends FunctionImplementation {}

@A2uiGenFunction('withData')
class WithDataContextFunction extends \$WithDataContextFunction {
  WithDataContextFunction();
  
  static void call({
    required DataContext dataContext,
    required String message,
  }) {}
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

      final PropsReader reader = PropsReader();
      final InterfaceElement dataContextClass = classNamed(
        library,
        'WithDataContextFunction',
      );

      final FunctionModel model = reader.readFunction(dataContextClass);

      // DataContext should not appear as a field
      final bool hasDataContextField = model.fields.any(
        (f) => f.name == 'dataContext',
      );
      expect(hasDataContextField, isFalse);
    });
  });
}

// Helper extension for firstWhereOrNull
extension IterableExtension<T> on Iterable<T> {
  T? firstWhereOrNull(bool Function(T element) test) {
    for (final T element in this) {
      if (test(element)) return element;
    }
    return null;
  }
}
