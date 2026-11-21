import 'package:a2ui_core/a2ui_core.dart';
import 'package:a2ui_flutter/a2ui_flutter.dart';
import 'package:flutter/foundation.dart';

import 'alert_function.dart';
import 'table_catalog.dart';
import 'ui/button_component.dart';
import 'ui/table_component.dart';

/// The catalog the renderer runs: the agent-facing [tableCatalogDefinition]
/// paired with the Flutter-backed [TableComponent], [ButtonComponent], and
/// [ColumnComponent] that draw its components, and the [AlertFunction].
///
/// The split lives in the source; the renderer needs them together, so they are
/// composed here. The field-by-field copy into [CatalogImplementation] is the
/// generated [tableCatalogFrom] helper.
final CatalogImplementation tableCatalog = tableCatalogFrom(
  tableCatalogDefinition,
  a2uiTableCatalogComponents,
  a2uiTableCatalogFunctions,
);

/// Owns the A2UI renderer: the [MessageProcessor] that validates incoming
/// messages and the list of [SurfaceModel]s it draws from.
///
/// Free of presentation state and of model traffic: [TurnRunner] feeds accepted
/// messages into [processor]; this class only tracks the surfaces so the UI can
/// redraw on create/delete.
class SurfaceRenderer {
  SurfaceRenderer() {
    processor = MessageProcessor<ComponentImplementation>(
      catalogs: [tableCatalog],
      defaultVersion: A2uiProtocolVersion.v1_0,
      // TurnRunner's RendererState checks each streamed message, so the renderer
      // skips its own graph checks a half-streamed surface would fail.
      validationConfig: ValidationConfig.relaxed,
    );
    processor.model.onSurfaceCreated.subscribe(_addSurface);
    processor.model.onSurfaceDeleted.subscribe(_removeSurface);
  }

  /// The renderer the [TurnRunner] binds its [RendererState] to.
  late final MessageProcessor<ComponentImplementation> processor;

  /// The surfaces the renderer currently holds, in creation order.
  final ValueNotifier<List<SurfaceModel<ComponentImplementation>>> surfaces =
      ValueNotifier(const []);

  /// Releases the renderer and its surface notifier.
  void dispose() {
    surfaces.dispose();
    processor.dispose();
  }

  /// Deletes every surface the renderer holds, so the next reply draws on a
  /// clean canvas.
  void clearSurfaces() {
    for (final String id
        in processor.model.allSurfaces.map((s) => s.id).toList()) {
      processor.model.deleteSurface(id);
    }
  }

  void _addSurface(SurfaceModel<ComponentImplementation> surface) {
    surfaces.value = [...surfaces.value, surface];
  }

  void _removeSurface(String surfaceId) {
    surfaces.value = [
      for (final s in surfaces.value)
        if (s.id != surfaceId) s,
    ];
  }
}
