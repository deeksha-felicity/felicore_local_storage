import 'dart:convert';

import '../../../core/logging/sdk_logger.dart';
import '../../../core/storage/key_value_store.dart';
import '../save_provider.dart';
import '../save_result.dart';
import '../save_serializer.dart';

/// Key/value backend over [KeyValueStore]. Pref scheme `save_<key>` plus an index
/// `__save_keys__` (JSON list). Always compact JSON. Port of Unity
/// `PlayerPrefsSaveProvider` (06-save §7.9). The Unity main-thread guard is dropped —
/// `shared_preferences` is async and thread-agnostic (§12).
class SharedPrefsSaveProvider implements SaveProvider {
  SharedPrefsSaveProvider({
    required KeyValueStore store,
    required SaveSerializer serializer,
    SDKLogger? logger,
  })  : _store = store,
        _serializer = serializer,
        _log = logger ?? SDKLogger.forModule('Save');

  static const String _indexKey = '__save_keys__';
  final KeyValueStore _store;
  final SaveSerializer _serializer;
  final SDKLogger _log;
  final Set<String> _known = {};
  bool _initialized = false;

  @override
  String get providerId => 'SharedPrefs';
  @override
  bool get isInitialized => _initialized;
  @override
  bool get supportsCloud => false;

  String _prefKey(String key) => 'save_$key';

  @override
  Future<bool> initialize() async {
    final raw = _store.getString(_indexKey) ?? '[]';
    try {
      _known.addAll((jsonDecode(raw) as List).cast<String>());
    } catch (_) {}
    _initialized = true;
    return true;
  }

  Future<void> _saveIndex() =>
      _store.setString(_indexKey, jsonEncode(_known.toList()));

  @override
  Future<SaveResult> saveData(String key, Object? data,
      {bool useMainThread = false}) async {
    try {
      final json = _serializer.buildWrapper(key, data, pretty: false);
      await _store.setString(_prefKey(key), json);
      if (_known.add(key)) await _saveIndex();
      return SaveResult.ok();
    } catch (e) {
      _log.error('SAVE_WRITE_FAIL', fields: {'key': key}, error: e);
      return SaveResult.fail(e.toString());
    }
  }

  @override
  Future<SaveLoadResult<Object?>> loadData(String key,
      {bool useMainThread = false}) async {
    if (!_store.containsKey(_prefKey(key))) return SaveLoadResult.notFound(null);
    try {
      final raw = _store.getString(_prefKey(key));
      if (raw == null) return SaveLoadResult.notFound(null);
      final parsed = _serializer.parseWrapper(raw);
      return SaveLoadResult.ok(parsed.data, metadata: parsed.metadata);
    } catch (e) {
      _log.error('SAVE_READ_FAIL', fields: {'key': key}, error: e);
      return SaveLoadResult.fail(e.toString());
    }
  }

  @override
  Future<bool> delete(String key) async {
    await _store.remove(_prefKey(key));
    if (_known.remove(key)) await _saveIndex();
    return true;
  }

  @override
  Future<bool> exists(String key) async => _store.containsKey(_prefKey(key));

  @override
  Future<List<String>> keys() async => _known.toList();

  @override
  Future<SyncResult> syncWithCloud() async => SyncResult.notSupported();

  @override
  void dispose() {}
}
