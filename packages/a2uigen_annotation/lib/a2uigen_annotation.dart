/// The annotation surface `a2uigen` reads; host apps import these
/// instead of re-declaring them.
library;

export 'src/a2ui_node.dart' show A2uiGenNode;
export 'src/annotations.dart'
    show
        A2uiGenAction,
        A2uiGenCatalog,
        A2uiGenChild,
        A2uiGenChildList,
        A2uiGenComponent,
        A2uiGenFormat,
        A2uiGenFunction,
        A2uiGenProp,
        A2uiGenProps,
        A2uiGenRef,
        A2uiGenScalar,
        A2uiGenWritable,
        ActionContract,
        CallContract,
        ComponentSpec,
        FunctionSpec;
