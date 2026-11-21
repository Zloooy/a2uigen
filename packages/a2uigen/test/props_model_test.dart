/// [PropsModel] / [FunctionModel] class/base/method name pins.
library;

import 'package:a2uigen/src/props_model.dart';
import 'package:a2uigen/src/schema_introspect.dart' show ScalarType;
import 'package:flutter_test/flutter_test.dart';

PropsModel tablePropsModel() {
  return PropsModel(
    propsClassName: 'TableProps',
    componentName: 'Table',
    fields: <PropFieldEntry>[
      PropFieldEntry(
        name: 'caption',
        kind: PropFieldKind.string,
        required: false,
        nullable: true,
        scalar: ScalarType.string,
      ),
    ],
    componentClassName: 'TableComponent',
    componentBaseName: r'$TableComponent',
    builderName: 'build',
  );
}

FunctionModel alertFunctionModel() {
  return FunctionModel(
    argsClassName: 'AlertFunctionArgs',
    functionName: 'alert',
    fields: <PropFieldEntry>[
      PropFieldEntry(
        name: 'message',
        kind: PropFieldKind.string,
        required: true,
        nullable: false,
        scalar: ScalarType.string,
      ),
    ],
    returnType: A2uiReturnType.string,
    // The void body: the emitter's execute-forwarding branches on this.
    bodyReturnsVoid: true,
    functionClassName: 'AlertFunction',
    functionBaseName: r'$AlertFunction',
    bodyName: 'call',
    bodyReturnType: 'void',
  );
}

FunctionModel formatPriceFunctionModel() {
  return FunctionModel(
    argsClassName: 'FormatPriceArgs',
    functionName: 'formatPrice',
    fields: <PropFieldEntry>[
      PropFieldEntry(
        name: 'amount',
        kind: PropFieldKind.number,
        required: true,
        nullable: false,
        scalar: ScalarType.number,
      ),
    ],
    returnType: A2uiReturnType.string,
    functionClassName: 'FormatPriceFunction',
    functionBaseName: r'$FormatPriceFunction',
    bodyName: 'call',
    bodyReturnType: 'String',
  );
}

void main() {
  group('PropsModel carries the unified class/base/method names', () {
    test('the annotated class name round-trips', () {
      expect(tablePropsModel().componentClassName, 'TableComponent');
    });

    test(
      'the generated base name round-trips verbatim, dollar sign included',
      () {
        expect(tablePropsModel().componentBaseName, r'$TableComponent');
      },
    );

    test('builderName carries the build method name', () {
      // build METHOD name, not the old `buildTable` helper spelling.
      expect(tablePropsModel().builderName, 'build');
    });

    test('the props class name is the AST lexeme, dollar-free and '
        'Props-suffixed', () {
      final PropsModel model = tablePropsModel();
      expect(model.propsClassName, 'TableProps');
      expect(model.propsClassName, isNot(contains(r'$')));
    });

    test('the derived getters are unchanged by the new fields', () {
      final PropsModel model = tablePropsModel();
      expect(model.hasWritable, isFalse);
      expect(model.childMode, ChildMode.buildChild);
      expect(model.takesBuildChild, isTrue);
      expect(model.nestedFields, isEmpty);
    });
  });

  group('FunctionModel carries the unified class/base/method names', () {
    test('the annotated class name round-trips', () {
      expect(alertFunctionModel().functionClassName, 'AlertFunction');
    });

    test(
      'the generated base name round-trips verbatim, dollar sign included',
      () {
        expect(alertFunctionModel().functionBaseName, r'$AlertFunction');
      },
    );

    test('bodyName carries the call method name', () {
      expect(alertFunctionModel().bodyName, 'call');
    });

    test(
      'bodyReturnType carries the Dart spelling of the call return type',
      () {
        // void function spells `void`.
        expect(alertFunctionModel().bodyReturnType, 'void');
      },
    );

    test('bodyReturnType carries the Dart spelling for a value return too', () {
      // value-returning side spells 'String'.
      expect(formatPriceFunctionModel().bodyReturnType, 'String');
    });

    test(
      'bodyReturnType rides beside bodyReturnsVoid without replacing it',
      () {
        // coexists with bodyReturnsVoid.
        final FunctionModel model = alertFunctionModel();
        expect(model.bodyReturnsVoid, isTrue);
        expect(model.bodyReturnType, 'void');
      },
    );

    test('a value-returning function spells its Dart return type', () {
      final FunctionModel model = formatPriceFunctionModel();
      expect(model.bodyName, 'call');
      expect(model.bodyReturnType, 'String');
      expect(model.bodyReturnsVoid, isFalse);
    });

    test(
      'the args class name is the AST lexeme, dollar-free and Args-suffixed',
      () {
        final FunctionModel model = alertFunctionModel();
        expect(model.argsClassName, 'AlertFunctionArgs');
        expect(model.argsClassName, isNot(contains(r'$')));
      },
    );

    test('the derived getters are unchanged by the new fields', () {
      final FunctionModel model = alertFunctionModel();
      expect(model.hasWritable, isFalse);
      expect(model.needsListHelper, isFalse);
    });
  });

  group('the class names are independent of the contract names', () {
    test('a contract name that is not a prefix of the class names still '
        'round-trips', () {
      // class names come from the AST, not the contract `name`.
      final PropsModel model = PropsModel(
        propsClassName: 'MetricCardProps',
        componentName: 'KPI',
        fields: <PropFieldEntry>[],
        componentClassName: 'MetricCardComponent',
        componentBaseName: r'$MetricCardComponent',
        builderName: 'build',
      );
      expect(model.componentName, 'KPI');
      expect(model.componentClassName, 'MetricCardComponent');
      expect(model.componentBaseName, r'$MetricCardComponent');
    });
  });
}
