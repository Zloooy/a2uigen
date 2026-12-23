/// The annotation surface `a2uigen` reads; host apps import these
/// instead of re-declaring them.
library;

export 'src/annotations.dart'
    show
        ActionContract,
        A2uiAction,
        A2uiAllOfSchema,
        A2uiAnyOfSchema,
        A2uiCall,
        A2uiChild,
        A2uiChildList,
        A2uiFunctionCallSchema,
        A2uiGenCatalog,
        A2uiGenComponent,
        A2uiGenFunction,
        A2uiGenProp,
        A2uiGenProps,
        A2uiGenRef,
        A2uiOneOfSchema,
        A2uiRawSchema,
        A2uiRefSchema,
        A2uiSchema,
        A2uiWritable,
        CallContract,
        ComponentSpec,
        FunctionSpec,
        A2uiFunctionReturn,
        A2uiStringReturn,
        A2uiNumberReturn,
        A2uiBooleanReturn,
        A2uiArrayReturn,
        A2uiAnyReturn,
        A2uiVoidReturn,
        A2uiValidationResultReturn,
        A2uiObjectReturn;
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
