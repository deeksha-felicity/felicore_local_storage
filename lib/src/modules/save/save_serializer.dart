import 'dart:convert';

import 'save_result.dart';
import 'save_type_registry.dart';
import 'saveable.dart';

/// Result of parsing a stored record: the revived inner data + its metadata.
class ParsedRecord {
  ParsedRecord(this.data, this.metadata);
  final Object? data;
  final SaveMetadata metadata;
}

/// Builds/parses the `SaveWrapper` envelope and handles polymorphism + ISaveable hooks.
/// Shared by all providers. Mirrors the Unity `SaveWrapper` + Newtonsoft pipeline
/// (06-save §5, §7.6-7.9), adapted to Dart per §12 (explicit toJson + `$type` registry).
class SaveSerializer {
  SaveSerializer({SaveTypeRegistry? registry, this.saveVersion = 1})
      : registry = registry ?? SaveTypeRegistry.instance;

  final SaveTypeRegistry registry;
  final int saveVersion;

  // .NET ticks <-> Dart DateTime so timestamps stay wire-compatible with Unity saves.
  static const int _epochTicks = 621355968000000000;
  static int _toTicks(DateTime dt) =>
      dt.toUtc().microsecondsSinceEpoch * 10 + _epochTicks;
  static DateTime _fromTicks(int ticks) =>
      DateTime.fromMicrosecondsSinceEpoch((ticks - _epochTicks) ~/ 10, isUtc: true);

  /// Build the wrapper JSON string. [data] may be a JSON-encodable structure, a registered
  /// polymorphic type, or a [Saveable]. `onBeforeSave` fires before serialization.
  String buildWrapper(String key, Object? data, {required bool pretty}) {
    if (data is Saveable) data.onBeforeSave();
    final inner = jsonEncode(_prepare(data)); // double-encoded payload (§5)
    final wrapper = <String, dynamic>{
      'version': saveVersion,
      'timestamp': _toTicks(DateTime.now()),
      'key': key,
      'data': inner,
    };
    return pretty
        ? const JsonEncoder.withIndent('  ').convert(wrapper)
        : jsonEncode(wrapper);
  }

  /// Parse a wrapper JSON string into revived data + metadata. (The `onAfterLoad` hook is
  /// fired by SaveManager on the mapped result.) Throws on malformed input → Fail result.
  ParsedRecord parseWrapper(String raw) {
    final w = jsonDecode(raw) as Map<String, dynamic>;
    final version = (w['version'] as num?)?.toInt() ?? 0;
    final tsRaw = w['timestamp'];
    final ts = tsRaw is int
        ? _fromTicks(tsRaw)
        : (tsRaw is num
            ? _fromTicks(tsRaw.toInt())
            : DateTime.tryParse('$tsRaw')?.toUtc() ??
                DateTime.fromMillisecondsSinceEpoch(0, isUtc: true));
    final innerRaw = w['data'];
    final decoded = innerRaw is String ? jsonDecode(innerRaw) : innerRaw;
    final data = _revive(decoded);
    return ParsedRecord(
        data, SaveMetadata(version: version, timestamp: ts, key: '${w['key'] ?? ''}'));
  }

  /// Deep JSON clone via the same prepare/revive pipeline.
  Object? clone(Object? data) => _revive(jsonDecode(jsonEncode(_prepare(data))));

  // ---- internals ----

  Object? _prepare(Object? v) {
    if (v == null || v is num || v is bool || v is String) return v;
    if (registry.isRegistered(v.runtimeType)) {
      return {for (final e in registry.encode(v).entries) e.key: _prepare(e.value)};
    }
    if (v is Map) {
      return {for (final e in v.entries) '${e.key}': _prepare(e.value)};
    }
    if (v is Iterable) return v.map(_prepare).toList();
    // Last resort: assume the object exposes toJson() (json.encode will call it).
    return v;
  }

  Object? _revive(Object? v) {
    if (v is Map) {
      final m = {for (final e in v.entries) '${e.key}': _revive(e.value)};
      if (m.containsKey(SaveTypeRegistry.typeKey)) {
        return registry.decode(m.cast<String, dynamic>());
      }
      return m;
    }
    if (v is List) return v.map(_revive).toList();
    return v;
  }
}
