/// Tests for Step 3 — Preserve reverse-schema generation and arbitrary API schemas.
library;

import 'package:a2uigen/src/props_reader.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:test/test.dart';

import 'synthetic_library.dart';

const String kStep3AnnotationStandIns = r'''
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
  group('Step 3 — Named parameter signatures in props surface', () {
    test('component build method has named parameters matching props fields', () async {
      const String hostSource = r'''
import 'package:a2uigen_annotation/a2uigen_annotation.dart';
import 'package:a2ui_core/a2ui_core.dart';
class BuildContext {}
class Widget {}
class A2uiWritable<T> { const A2uiWritable({required this.value, this.canWrite = false}); final T value; final bool canWrite; }
abstract class $TestComponent extends ComponentImplementation {}
@A2uiGenComponent('Test')
class TestComponent extends $TestComponent {
  static Widget build({
    required String label,
    @A2uiGenProp.action() required NodeAction? onPress,
    required A2uiWritable<String> value,
    required BuildContext context,
  }) => throw UnimplementedError();
}
''';
      final LibraryElement library = await resolveSyntheticLibraryWith(
        <SyntheticFile>[
          const SyntheticFile(
            kA2uiAnnotationCanonicalUri,
            kStep3AnnotationStandIns,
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
      final InterfaceElement componentClass = classNamed(
        library,
        'TestComponent',
      );
      final model = PropsReader().readProps(componentClass);
      expect(model.componentName, equals('Test'));
      expect(model.fields, isNotEmpty);
      expect(model.directParams, isTrue);
    });

    test(
      'function call method has named parameters matching args fields',
      () async {
        const String hostSource = r'''
import 'package:a2uigen_annotation/a2uigen_annotation.dart';
class DataContext {}
abstract class $GreetFunction extends FunctionImplementation {}
@A2uiGenFunction('greet')
class GreetFunction extends $GreetFunction {
  static String call({
    required String name,
    required String salutation,
    required DataContext dataContext,
  }) => 'Hello';
}
''';
        final LibraryElement library = await resolveSyntheticLibraryWith(
          <SyntheticFile>[
            const SyntheticFile(
              kA2uiAnnotationCanonicalUri,
              kStep3AnnotationStandIns,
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
        final InterfaceElement functionClass = classNamed(
          library,
          'GreetFunction',
        );
        final model = PropsReader().readFunction(functionClass);
        expect(model.functionName, equals('greet'));
        expect(model.fields, isNotEmpty);
        expect(model.directParams, isTrue);
      },
    );
  });
}
