import 'package:a2uigen_annotation/a2uigen_annotation.dart';
import 'package:a2ui_core/a2ui_core.dart';
import 'package:a2ui_flutter/a2ui_flutter.dart';
import 'package:json_schema_builder/json_schema_builder.dart';
import 'package:material_ui/material_ui.dart';

part 'text_field_component.a2ui.g.dart';

/// The `TextField` component's props: the single source of truth for its
/// contract.
///
/// `label` is the static text above the field. `value` carries
/// `@A2uiGenWritable()` and classifies as a two-way property: the generated mixin
/// gives it a getter that reads the bound text (unwrapping the resolved
/// binding) and a setter that writes each edit back through the data path the
/// SDK resolved for `value`. [canWriteValue] tells the builder whether a data
/// path is bound at all — a literal `value` renders the field disabled.
@A2uiGenProps()
abstract class TextFieldProps({
  @A2uiGenProp(description: 'The text shown above the field')
  @override
  required final String label,
  @A2uiGenWritable()
  @A2uiGenProp(description: 'The data path the field reads and writes')
  String? value,
}) with _$TextFieldProps;

/// The `TextField` component's implementation: the generated
/// [textFieldComponentApi]'s contract paired with the widget that draws it.
///
/// A `TextField` has no child property and declares an empty
/// `allowedChildren`, so [TextFieldComponent.build] takes no
/// `ChildWidgetBuilder`.
@A2uiGenComponent('TextField', allowedChildren: [])
class TextFieldComponent extends $TextFieldComponent {
  TextFieldComponent();

  /// The catalog entry carrier this class inherits from `$TextFieldComponent`
  /// (`static const ComponentSpec spec`), re-declared so the
  /// `@A2uiGenCatalog(components: [TextFieldComponent.spec])` entry names this
  /// class.
  static const ComponentSpec spec = $TextFieldComponent.spec;

  static Widget build(
    BuildContext context,
    A2uiGenNode node,
    TextFieldProps props,
  ) {
    final String value = props.value ?? '';
    return _TextField(
      label: props.label,
      value: value,
      write: props.canWriteValue ? (String text) => props.value = text : null,
    );
  }
}

class _TextField extends StatefulWidget {
  const _TextField({
    required this.label,
    required this.value,
    required this.write,
  });

  final String label;
  final String value;
  final void Function(String text)? write;

  @override
  State<_TextField> createState() => _TextFieldState();
}

class _TextFieldState extends State<_TextField> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.value,
  );

  @override
  void didUpdateWidget(_TextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A bound field shows the bound value; a literal one keeps its edit.
    if (widget.write != null && widget.value != _controller.text) {
      _controller.value = TextEditingValue(
        text: widget.value,
        selection: TextSelection.collapsed(offset: widget.value.length),
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String text) {
    widget.write?.call(text);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _controller,
      enabled: widget.write != null,
      decoration: InputDecoration(
        labelText: widget.label,
        border: const OutlineInputBorder(),
        isDense: true,
      ),
      maxLines: 1,
      onChanged: _onChanged,
    );
  }
}
