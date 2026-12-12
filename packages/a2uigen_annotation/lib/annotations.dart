/// The pure-Dart annotation surface (no Flutter/a2ui_flutter dependency).
///
/// Use this entrypoint from build_runner / VM builders that must not pull in
/// `dart:ui`. The main `a2uigen_annotation.dart` barrel also re-exports these.
library;

export 'src/annotations.dart';
