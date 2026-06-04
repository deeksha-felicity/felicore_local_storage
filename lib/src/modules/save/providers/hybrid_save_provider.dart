import '../../../core/logging/sdk_logger.dart';
import '../save_provider.dart';
import '../save_result.dart';

/// Wraps a file provider + a key/value provider. File is the mandatory default save target;
/// saves go to file only; loads try file (real hit = `metadata != null`) then fall back to
/// prefs, surfacing corruption over not-found. Port of Unity `HybridSaveProvider` (§7.10).
class HybridSaveProvider implements SaveProvider {
  HybridSaveProvider({
    required this.fileProvider,
    required this.prefsProvider,
    SDKLogger? logger,
  }) : _log = logger ?? SDKLogger.forModule('Save');

  final SaveProvider fileProvider;
  final SaveProvider prefsProvider;
  final SDKLogger _log;
  bool _initialized = false;

  @override
  String get providerId => 'Hybrid';
  @override
  bool get isInitialized => _initialized;
  @override
  bool get supportsCloud => false;

  @override
  Future<bool> initialize() async {
    final fileOk = await fileProvider.initialize();
    if (!fileOk) {
      _log.error('SAVE_HYBRID_FILE_INIT_FAIL');
      return false; // file is mandatory (§7.10)
    }
    await prefsProvider.initialize(); // prefs failure tolerated
    _initialized = true;
    return true;
  }

  @override
  Future<SaveResult> saveData(String key, Object? data,
          {bool useMainThread = false}) =>
      fileProvider.saveData(key, data, useMainThread: useMainThread); // file only

  @override
  Future<SaveLoadResult<Object?>> loadData(String key,
      {bool useMainThread = false}) async {
    final fileResult = await fileProvider.loadData(key, useMainThread: useMainThread);
    if (fileResult.success && fileResult.metadata != null) return fileResult; // real hit

    final prefsResult = await prefsProvider.loadData(key, useMainThread: true);
    if (prefsResult.success && prefsResult.data != null) {
      _log.debug('SAVE_HYBRID_PREFS_FALLBACK', fields: {'key': key});
      return prefsResult;
    }
    if (!fileResult.success && fileResult.error != null) {
      return SaveLoadResult.fail(fileResult.error!); // surface corruption over not-found
    }
    if (!prefsResult.success && prefsResult.error != null) {
      return SaveLoadResult.fail(prefsResult.error!);
    }
    return SaveLoadResult.notFound(null);
  }

  @override
  Future<bool> delete(String key) async {
    final fileExisted = await fileProvider.exists(key);
    final prefsExisted = await prefsProvider.exists(key);
    final f = await fileProvider.delete(key);
    final p = await prefsProvider.delete(key);
    if (fileExisted && prefsExisted) return f && p;
    if (fileExisted) return f;
    if (prefsExisted) return p;
    return true; // idempotent
  }

  @override
  Future<bool> exists(String key) async =>
      (await fileProvider.exists(key)) || (await prefsProvider.exists(key));

  @override
  Future<List<String>> keys() async =>
      {...await fileProvider.keys(), ...await prefsProvider.keys()}.toList();

  @override
  Future<SyncResult> syncWithCloud() async => SyncResult.notSupported();

  @override
  void dispose() {
    fileProvider.dispose();
    prefsProvider.dispose();
  }
}
