import 'package:a2uigen_annotation/a2uigen_annotation.dart';
import 'package:a2ui_core/a2ui_core.dart';
import 'package:a2ui_flutter/a2ui_flutter.dart';
import 'package:json_schema_builder/json_schema_builder.dart';
import 'package:material_ui/material_ui.dart';

part 'duration_picker_component.a2ui.g.dart';

/// The `DurationPicker` component's props: the single source of truth for its
/// contract.
///
/// `label` is the static text above the field. `value` carries
/// `@A2uiGenWritable()` and classifies as a two-way property: the generated mixin
/// gives it a getter that reads the bound duration (whole minutes) and a
/// setter that writes a picked duration back through the data path the SDK
/// resolved for `value`. [canWriteValue] tells the builder whether a data path
/// is bound at all — a literal `value` renders the field disabled.
@A2uiGenProps()
abstract class DurationPickerProps({
  @A2uiGenProp(description: 'The text shown above the field')
  @override
  required final String label,
  @A2uiGenWritable()
  @A2uiGenProp(description: 'The data path holding a duration in whole minutes')
  int? value,
}) with _$DurationPickerProps;

/// The `DurationPicker` component's implementation: the generated
/// [durationPickerComponentApi]'s contract paired with the widget that draws
/// it.
///
/// The field shows the bound `value` — a whole number of minutes — and opens
/// a Material [TimePickerDialog] when tapped. The picked hour and minute are
/// written back to the bound path as minutes. A literal `value` renders the
/// field disabled.
@A2uiGenComponent('DurationPicker', allowedChildren: [])
class DurationPickerComponent extends $DurationPickerComponent {
  DurationPickerComponent();

  /// The catalog entry carrier this class inherits from
  /// `$DurationPickerComponent` (`static const ComponentSpec spec`),
  /// re-declared so the `@A2uiGenCatalog(components:
  /// [DurationPickerComponent.spec])` entry names this class.
  static const ComponentSpec spec = $DurationPickerComponent.spec;

  static Widget build(
    BuildContext context,
    A2uiGenNode node,
    DurationPickerProps props,
  ) {
    final int? minutes = props.value;
    final bool enabled = props.canWriteValue;
    return _DurationPicker(
      label: props.label,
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
              props.value = picked.hour * 60 + picked.minute;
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
