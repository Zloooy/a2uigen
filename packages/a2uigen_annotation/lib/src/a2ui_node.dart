/// The universal `ComponentNode` wrapper handed to every annotated builder:
/// forwards every member of the wrapped node unchanged except `props`, which it
/// does not expose at all — decoded props, including a two-way
/// (`@A2uiGenWritable`) field's getter, setter and `canWrite<PascalField>`
/// capability, live only in the generated props record, so there is no second,
/// untyped way in.
library;

import 'package:a2ui_core/a2ui_core.dart';
import 'package:a2ui_flutter/a2ui_flutter.dart';

/// The node every `@A2uiGenComponent` builder receives, in place of the raw
/// [ComponentNode].
class A2uiGenNode implements ComponentNode<ComponentImplementation> {
  /// Wraps the resolved [node] the renderer is building.
  const A2uiGenNode(this._node);

  final ComponentNode<ComponentImplementation> _node;

  @override
  String get instanceId => _node.instanceId;

  @override
  String get componentId => _node.componentId;

  @override
  String get type => _node.type;

  @override
  String get dataPath => _node.dataPath;

  @override
  ComponentImplementation? get impl => _node.impl;

  @override
  NodeState get state => _node.state;

  @override
  ComponentContext? get context => _node.context;

  @override
  ReadonlySignal<Map<String, Object?>?> get metadata => _node.metadata;

  // `props` is deliberately absent; `noSuchMethod` catches it, so reaching for
  // it is a programming error, not a silent `null`.
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnsupportedError(
    'A2uiGenNode does not expose props; read decoded properties from the '
    'generated props record passed to the builder.',
  );

  @override
  EventSource<void> get onDestroyed => _node.onDestroyed;

  @override
  bool get disposed => _node.disposed;

  @override
  bool get isPlaceholder => _node.isPlaceholder;

  @override
  void addCleanup(void Function() cleanup) => _node.addCleanup(cleanup);

  @override
  Map<String, Object?> toJson() => _node.toJson();
}
