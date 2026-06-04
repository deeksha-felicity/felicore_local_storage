import 'dart:convert';

import '../../../core/logging/sdk_logger.dart';
import '../../../core/storage/json_file_store.dart';
import '../../../core/storage/storage_utils.dart';
import '../save_provider.dart';
import '../save_result.dart';
import '../save_serializer.dart';

/// One JSON file per key, atomic temp-write+rename, disk-space pre-checks, orphan-temp
/// cleanup at init. Port of Unity `LocalFileSaveProvider` (06-save §7.6-7.8).
///
/// Filename sanitization fix (discrepancy register): Unity replaced invalid chars with `_`,
/// which could collide distinct keys (PRD ambiguity #3). We percent-encode so the mapping is
/// reversible and collision-free.
class LocalFileSaveProvider implements SaveProvider {
  LocalFileSaveProvider({
    required JsonFileStore store,
    required SaveSerializer serializer,
    this.extension = '.json',
    this.prettyPrint = false,
    SDKLogger? logger,
  })  : _store = store,
        _serializer = serializer,
        _log = logger ?? SDKLogger.forModule('Save');

  final JsonFileStore _store;
  final SaveSerializer _serializer;
  final String extension;
  final bool prettyPrint;
  final SDKLogger _log;

  static const int _oneMb = 1024 * 1024;
  bool _initialized = false;

  @override
  String get providerId => 'LocalFile';
  @override
  bool get isInitialized => _initialized;
  @override
  bool get supportsCloud => false;

  static final RegExp _unsafe = RegExp(r'[^A-Za-z0-9._-]');
  String _fileName(String key) {
    final safe = key.replaceAllMapped(_unsafe,
        (m) => '%${m[0]!.codeUnitAt(0).toRadixString(16).padLeft(2, '0')}');
    return '$safe$extension';
  }

  String _keyFromFile(String fileName) {
    var name = fileName;
    if (name.endsWith(extension)) {
      name = name.substring(0, name.length - extension.length);
    }
    return Uri.decodeFull(name);
  }

  @override
  Future<bool> initialize() async {
    await _store.cleanupTemps(); // remove orphaned *.tmp (§7.8)
    _initialized = true;
    return true;
  }

  @override
  Future<SaveResult> saveData(String key, Object? data,
      {bool useMainThread = false}) async {
    if (!StorageUtils.hasEnoughDiskSpace('', _oneMb)) {
      _log.error('SAVE_NO_DISK', fields: {'key': key, 'stage': 'pre'});
      return SaveResult.fail('Insufficient disk space');
    }
    try {
      final json = _serializer.buildWrapper(key, data, pretty: prettyPrint);
      if (!StorageUtils.hasEnoughDiskSpace('', utf8.encode(json).length * 2)) {
        _log.error('SAVE_NO_DISK', fields: {'key': key, 'stage': 'sized'});
        return SaveResult.fail('Insufficient disk space');
      }
      await _store.write(_fileName(key), json); // atomic temp+rename inside the store
      return SaveResult.ok();
    } catch (e) {
      _log.error('SAVE_WRITE_FAIL', fields: {'key': key}, error: e);
      return SaveResult.fail(e.toString());
    }
  }

  @override
  Future<SaveLoadResult<Object?>> loadData(String key,
      {bool useMainThread = false}) async {
    final raw = await _store.read(_fileName(key));
    if (raw == null) return SaveLoadResult.notFound(null);
    try {
      final parsed = _serializer.parseWrapper(raw);
      return SaveLoadResult.ok(parsed.data, metadata: parsed.metadata);
    } catch (e) {
      _log.error('SAVE_READ_FAIL', fields: {'key': key}, error: e);
      return SaveLoadResult.fail(e.toString());
    }
  }

  @override
  Future<bool> delete(String key) async {
    try {
      await _store.delete(_fileName(key));
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> exists(String key) async =>
      (await _store.read(_fileName(key))) != null;

  @override
  Future<List<String>> keys() async =>
      (await _store.list()).map(_keyFromFile).toList();

  @override
  Future<SyncResult> syncWithCloud() async => SyncResult.notSupported();

  @override
  void dispose() {}
}
