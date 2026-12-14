/// The annotation surface `a2uigen` reads; host apps import these
/// instead of re-declaring them.
library;

export 'src/a2ui_node.dart' show A2uiGenNode;
export 'src/annotations.dart'
    show
        ActionContract,
        A2uiAction,
        A2uiCall,
        A2uiChild,
        A2uiChildList,
        A2uiGenCatalog,
        A2uiGenComponent,
        A2uiGenFunction,
        A2uiGenProp,
        A2uiGenProps,
        A2uiGenRef,
        A2uiWritable,
        CallContract,
        ComponentSpec,
        FunctionSpec;
export 'src/codec.dart'
    show
        A2uiCodec,
        A2uiCodecContext,
        A2uiComponentCodecContext,
        A2uiFunctionCodecContext;
export 'src/codecs.dart'
    show
        A2uiConstrainedCodec,
        A2uiExactCodec,
        A2uiRawCodec,
        any,
        boolean,
        booleanList,
        dynamicValue,
        integer,
        number,
        numberList,
        plainBoolean,
        plainNumber,
        plainString,
        string,
        stringList;
