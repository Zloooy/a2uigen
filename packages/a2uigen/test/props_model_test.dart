/// [PropsModel] / [FunctionModel] class/base/method name pins, plus the
/// `childMode` / `takesBuildChild` derivation the whole pipeline keys on (section
/// 3: an omitted `allowedChildren` is a leaf).
library;

import 'package:a2uigen/src/props_model.dart';
import 'package:a2uigen/src/common_schema.dart' show ScalarType;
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
      // Section 3 re-spells the DEFAULT: this model declares no child/children
      // prop and carries no `allowedChildren`, and an omitted `allowedChildren`
      // is a leaf, not "any child". The old pin read `ChildMode.buildChild` /
      // `takesBuildChild isTrue` here — the pin moved with the semantics, and the
      // full matrix is pinned in the "ChildMode derives from allowedChildren and
      // the child props" group below.
      expect(model.childMode, ChildMode.none);
      expect(model.takesBuildChild, isFalse);
      expect(model.nestedFields, isEmpty);
    });
  });

  group('ChildMode derives from allowedChildren and the child props', () {
    /// The same shape as [tablePropsModel] — one scalar field, no child prop —
    /// with the component-side `allowedChildren` argument spelled as [children]
    /// (null meaning the argument is omitted).
    PropsModel slotFreeModel(List<String>? children) => PropsModel(
      propsClassName: 'NoteProps',
      componentName: 'Note',
      componentClassName: 'NoteComponent',
      componentBaseName: r'$NoteComponent',
      builderName: 'build',
      allowedChildren: children,
      fields: <PropFieldEntry>[
        PropFieldEntry(
          name: 'text',
          kind: PropFieldKind.string,
          required: false,
          nullable: true,
          scalar: ScalarType.string,
        ),
      ],
    );

    /// A model carrying one child property of [kind] (`child` or `childList`)
    /// beside a scalar, with `allowedChildren` spelled as [children].
    PropsModel slotModel(PropFieldKind kind, List<String>? children) =>
        PropsModel(
          propsClassName: 'PanelProps',
          componentName: 'Panel',
          componentClassName: 'PanelComponent',
          componentBaseName: r'$PanelComponent',
          builderName: 'build',
          allowedChildren: children,
          fields: <PropFieldEntry>[
            PropFieldEntry(
              name: kind == PropFieldKind.child ? 'body' : 'items',
              kind: kind,
              required: false,
              nullable: true,
            ),
          ],
        );

    test('a slot-free model with the argument omitted is a leaf', () {
      final PropsModel model = slotFreeModel(null);
      expect(model.allowedChildren, isNull);
      expect(model.childMode, ChildMode.none);
      expect(model.takesBuildChild, isFalse);
    });

    test('a slot-free model with an empty allowedChildren is a leaf', () {
      final PropsModel model = slotFreeModel(const <String>[]);
      expect(model.childMode, ChildMode.none);
      expect(model.takesBuildChild, isFalse);
    });

    test('omitted and an explicit empty list derive identically', () {
      // The whole point of section 3: silence no longer means "any child", so the
      // two spellings must not diverge into different builder arities.
      expect(
        slotFreeModel(null).childMode,
        slotFreeModel(const <String>[]).childMode,
      );
      expect(
        slotFreeModel(null).takesBuildChild,
        slotFreeModel(const <String>[]).takesBuildChild,
      );
    });

    test('a non-empty allowedChildren with no child prop takes buildChild', () {
      // The names constrain WHICH components may nest; the slot the builder
      // renders children through exists on the renderer side regardless.
      final PropsModel model = slotFreeModel(const <String>['Button', 'Card']);
      expect(model.allowedChildren, <String>['Button', 'Card']);
      expect(model.childMode, ChildMode.buildChild);
      expect(model.takesBuildChild, isTrue);
    });

    test('a child prop with the argument omitted keeps the props slot', () {
      for (final PropFieldKind kind in <PropFieldKind>[
        PropFieldKind.child,
        PropFieldKind.childList,
      ]) {
        final PropsModel model = slotModel(kind, null);
        expect(
          model.childMode,
          ChildMode.props,
          reason: 'a $kind property drives the slot',
        );
        expect(model.takesBuildChild, isTrue);
      }
    });

    test(
      'a child prop beside a non-empty list stays props and keeps the list',
      () {
        final PropsModel model = slotModel(
          PropFieldKind.childList,
          const <String>['Button'],
        );
        expect(model.childMode, ChildMode.props);
        expect(model.takesBuildChild, isTrue);
        expect(model.allowedChildren, <String>['Button']);
      },
    );

    test('only a child or child-list property is a slot', () {
      // The derivation must not mistake any other structured property for a child
      // slot: on an omitted `allowedChildren` every one of these still reads as a
      // leaf. (A child property beside an EMPTY list is not modeled here — the
      // reader rejects that contradiction, see props_reader_test.dart; it is not
      // the getter's rule.) FAILS before section 3: the omitted argument still
      // derives `buildChild` for every kind in the list.
      for (final PropFieldKind kind in <PropFieldKind>[
        PropFieldKind.nestedProps,
        PropFieldKind.arrayOfNestedProps,
        PropFieldKind.action,
        PropFieldKind.writable,
        PropFieldKind.enumerated,
      ]) {
        final PropsModel model = PropsModel(
          propsClassName: '${kind.name}Props',
          componentName: '${kind.name}Host',
          componentClassName: '${kind.name}HostComponent',
          componentBaseName: r'$HostComponent',
          builderName: 'build',
          fields: <PropFieldEntry>[
            PropFieldEntry(
              name: 'value',
              kind: kind,
              required: false,
              nullable: true,
            ),
          ],
        );
        expect(
          model.childMode,
          ChildMode.none,
          reason: 'a $kind property opens no child slot',
        );
        expect(
          model.takesBuildChild,
          isFalse,
          reason: 'a $kind property is not a slot',
        );
      }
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
