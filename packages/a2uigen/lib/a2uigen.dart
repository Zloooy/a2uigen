/// Schema-driven component binding for A2UI: emits the props record, its
/// decoder, the `ComponentImplementation` adapter, and the catalog composition.
///
/// Sealed public surface: only `a2uiPropsBuilder` and the
/// `package:a2uigen_annotation` re-export.
library;

export 'package:a2uigen_annotation/a2uigen_annotation.dart';

export 'builder.dart' show a2uiPropsBuilder;
