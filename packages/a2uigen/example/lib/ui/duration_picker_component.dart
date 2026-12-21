import 'package:a2uigen_annotation/a2uigen_annotation.dart';
import 'package:json_schema_builder/json_schema_builder.dart';
import 'package:a2ui_core/a2ui_core.dart';
import 'package:a2ui_flutter/a2ui_flutter.dart';
import 'package:material_ui/material_ui.dart';

part 'duration_picker_component.a2ui.g.dart';

/// The `DurationPicker` component's implementation: the generated
/// [durationPickerComponentApi]'s contract paired with the widget that draws
/// it.
///
/// The field shows the bound `value` — a whole number of minutes — and opens
/// a Material [TimePickerDialog] when tapped. The picked hour and minute are
/// written back to the bound path as minutes. A literal `value` renders the
/// field disabled.
@A2uiGenComponent('DurationPicker')
class DurationPickerComponent extends $DurationPickerComponent {
  DurationPickerComponent();

  /// The catalog entry carrier this class takes from
  /// `$DurationPickerComponent` (`static const ComponentSpec spec`),
  /// re-declared so the `@A2uiGenCatalog(components:
  /// [DurationPickerComponent.spec])` entry names this class.
  static const ComponentSpec spec = $DurationPickerComponent.spec;

  static Widget build({
    /// The text shown above the field
    required String label,

    /// The data path holding a duration in whole minutes
    required A2uiWritable<int?> value,
    required BuildContext context,
  }) {
    final int? minutes = value.value;
    final bool enabled = value.canWrite;
    return _DurationPicker(
      label: label,
      minutes: minutes,
      enabled: enabled,
      onPick: !enabled
          ? null
          : () async {
              final TimeOfDay? picked = await showTimePicker(
                context: context,
                initialTime: TimeOfDay(
                  hour: ((minutes ?? 0) ~/ 60) % 24,
                  minute: (minutes ?? 0) % 60,
                ),
              );
              if (picked == null) return;
              value.write(picked.hour * 60 + picked.minute);
            },
    );
  }
}

class _DurationPicker extends StatelessWidget {
  const _DurationPicker({
    required this.label,
    required this.minutes,
    required this.enabled,
    required this.onPick,
  });

  final String label;
  final int? minutes;
  final bool enabled;
  final Future<void> Function()? onPick;

  @override
  Widget build(BuildContext context) {
    final int? minutes = this.minutes;
    final String display = minutes == null
        ? ''
        : '${minutes ~/ 60}h ${minutes % 60}m';
    return InkWell(
      onTap: enabled ? onPick : null,
      child: InputDecorator(
        isEmpty: display.isEmpty,
        decoration: InputDecoration(
          enabled: enabled,
          labelText: label,
          border: const OutlineInputBorder(),
          suffixIcon: const Icon(Icons.access_time),
        ),
        child: Text(display),
      ),
    );
  }
}
