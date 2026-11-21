/// Wires the A2UI props generator into a `build_runner` `Builder`.
library;

import 'package:build/build.dart' show Builder, BuilderOptions;
import 'package:source_gen/source_gen.dart' show PartBuilder;

import 'src/props_generator.dart';

/// Factory named in `build.yaml` (`builder_factories`). Writes `.a2ui.g.dart`
/// so it never collides with a host's own `.g.dart` outputs.
Builder a2uiPropsBuilder(BuilderOptions options) =>
    PartBuilder([A2uiGenPropsGenerator()], '.a2ui.g.dart');
