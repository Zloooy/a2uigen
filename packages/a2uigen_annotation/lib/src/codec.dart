/// The codec contract for A2UI property values and the decode context the
/// generated code passes to it.
library;

import 'package:a2ui_core/a2ui_core.dart';
import 'package:a2ui_flutter/a2ui_flutter.dart';

/// A const-constructible codec that owns the complete static schema of one
/// property and converts its wire value to and from the Dart type [T].
///
/// The generator reads [schema] and assembles the component or args schema from
/// these static parts; nothing computes a wire format at runtime. [decode]
/// receives a value that has already been recursively unwrapped, so it sees
/// plain JSON-shaped data and never a [ResolvedBinding].
abstract base class A2uiCodec<T> {
  /// Creates a codec.
  const A2uiCodec();

  /// The complete JSON Schema map for this property, in the marker form the
  /// generator emits (it may carry `commonTypesRef` / `catalogDefRef` markers).
  Map<String, Object?> get schema;

  /// Decodes the recursively unwrapped [raw] wire value into [T], or returns
  /// `null` when [raw] is absent or not representable as [T].
  T? decode(Object? raw, A2uiCodecContext ctx);

  /// Encodes [value] into its wire representation.
  Object? encode(T value, A2uiCodecContext ctx);

  /// The fallback value used when decoding yields no value, or `null` when this
  /// codec has no fallback.
  T? get fallback => null;

  /// Recursively strips [ResolvedBinding] wrappers from [value], returning the
  /// plain JSON-shaped data a codec decodes.
  ///
  /// Maps and lists are walked deeply; every [ResolvedBinding] is replaced by
  /// its unwrapped [ResolvedBinding.value] (which is itself unwrapped). Other
  /// values pass through unchanged.
  static Object? unwrapDeep(Object? value) {
    Object? current = value;
    while (current is ResolvedBinding<Object?>) {
      current = current.value;
    }
    if (current is List) {
      return <Object?>[for (final Object? item in current) unwrapDeep(item)];
    }
    if (current is Map) {
      return <String, Object?>{
        for (final MapEntry<Object?, Object?> entry in current.entries)
          '${entry.key}': unwrapDeep(entry.value),
      };
    }
    return current;
  }
}

/// The context passed to [A2uiCodec.decode] and [A2uiCodec.encode].
///
/// It exposes the property key, sibling lookup, and scalar helpers, but never
/// the component node or `BuildContext`. The [raw] value a codec receives is
/// already recursively unwrapped.
sealed class A2uiCodecContext {
  /// Creates a decode/encode context for [key].
  const A2uiCodecContext({required this.key});

  /// The name of the property being decoded or encoded.
  final String key;

  /// Looks up the sibling property [name] and returns its recursively unwrapped
  /// value, or `null` when the sibling is absent.
  Object? sibling(String name);

  /// Unwraps [value] one [ResolvedBinding] level, as [ComponentProps.unwrap].
  static Object? unwrap(Object? value) => ComponentProps.unwrap(value);

  /// Reads [value] as a [String], coercing numbers and booleans the way
  /// [ComponentProps.asString] does.
  static String? asString(Object? value) => ComponentProps.asString(value);

  /// Reads [value] as a [double], or `null` when it is not a number.
  static double? asNumber(Object? value) => ComponentProps.asNumber(value);

  /// Reads [value] as a [bool], or `null` when it is not a boolean (or a
  /// validation result).
  static bool? asBoolean(Object? value) => ComponentProps.asBoolean(value);
}

/// Decode/encode context for a component property, backed by [ComponentProps].
final class A2uiComponentCodecContext extends A2uiCodecContext {
  /// Creates a component-property context.
  const A2uiComponentCodecContext({required super.key, required this.props});

  /// The resolved component properties the property is read from.
  final ComponentProps props;

  @override
  Object? sibling(String name) => A2uiCodec.unwrapDeep(props[name]);
}

/// Decode/encode context for a function argument, backed by the raw arguments
/// map and the function's [DataContext].
final class A2uiFunctionCodecContext extends A2uiCodecContext {
  /// Creates a function-argument context.
  const A2uiFunctionCodecContext({
    required super.key,
    required this.args,
    required this.dataContext,
  });

  /// The raw arguments map the function was invoked with.
  final Map<String, Object?> args;

  /// The function's data context.
  final DataContext dataContext;

  @override
  Object? sibling(String name) => A2uiCodec.unwrapDeep(args[name]);
}
