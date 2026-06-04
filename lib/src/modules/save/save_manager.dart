import '../../core/events/sdk_event_bus.dart';
import '../../core/logging/sdk_logger.dart';
import 'providers/hybrid_save_provider.dart';
import 'save_events.dart';
import 'save_provider.dart';
import 'save_result.dart';
import 'save_serializer.dart';
import 'saveable.dart';

/// Cache-first, dirty-tracking persistence facade. Full port of Unity `SaveManager`
/// (06-save §3.1, §7). Adapted to Dart's single isolate: the `_stateLock` and
/// `useMainThread` threading are no-ops (§12), and `saveImmediate` is best-effort because
/// a Dart isolate cannot block on async work.
class SaveManager {
  SaveManager({
    required SaveProvider provider,
    required SDKEventBus bus,
    required SaveSerializer serializer,
    int saveVersion = 1,
    this.migrate,
    SDKLogger? logger,
  })  : _provider = provider,
        _bus = bus,
        _serializer = serializer,
        _saveVersion = saveVersion,
        _log = logger ?? SDKLogger.forModule('Save'),
        _isInitialized = true;

  /// Optional consumer migration hook applied on load given the stored [version]. The
  /// module performs no automatic migration (§7.11); this is opt-in.
  final Object? Function(int version, Object? data)? migrate;

  final SaveProvider _provider;
  final SDKEventBus _bus;
  final SaveSerializer _serializer;
  final int _saveVersion;
  final SDKLogger _log;
  bool _isInitialized;

  final Map<String, Object?> _cache = {};
  final Set<String> _dirtyKeys = {};
  final Set<String> _savingKeys = {};
  final Set<String> _loadingKeys = {};

  // ---- static-style callbacks (Unity `OnSaveStarted` etc.) ----
  final List<void Function(String key)> _onSaveStarted = [];
  final List<void Function(String key, bool success)> _onSaveCompleted = [];
  final List<void Function(String key)> _onLoadStarted = [];
  final List<void Function(String key, bool success)> _onLoadCompleted = [];

  void addOnSaveStarted(void Function(String) cb) => _onSaveStarted.add(cb);
  void removeOnSaveStarted(void Function(String) cb) => _onSaveStarted.remove(cb);
  void addOnSaveCompleted(void Function(String, bool) cb) => _onSaveCompleted.add(cb);
  void removeOnSaveCompleted(void Function(String, bool) cb) =>
      _onSaveCompleted.remove(cb);
  void addOnLoadStarted(void Function(String) cb) => _onLoadStarted.add(cb);
  void removeOnLoadStarted(void Function(String) cb) => _onLoadStarted.remove(cb);
  void addOnLoadCompleted(void Function(String, bool) cb) => _onLoadCompleted.add(cb);
  void removeOnLoadCompleted(void Function(String, bool) cb) =>
      _onLoadCompleted.remove(cb);

  void _fire(List<void Function(String)> l, String k) {
    for (final c in List.of(l)) {
      c(k);
    }
  }

  void _fire2(List<void Function(String, bool)> l, String k, bool s) {
    for (final c in List.of(l)) {
      c(k, s);
    }
  }

  // ---- state inspection ----
  bool get isReady => _isInitialized;
  int get saveVersion => _saveVersion;
  bool get isSaving => _savingKeys.isNotEmpty;
  bool get isLoading => _loadingKeys.isNotEmpty;
  bool get isBusy => isSaving || isLoading;
  bool isSavingKey(String key) => _savingKeys.contains(key);
  bool isLoadingKey(String key) => _loadingKeys.contains(key);
  List<String> get savingKeys => List.unmodifiable(_savingKeys);
  List<String> get loadingKeys => List.unmodifiable(_loadingKeys);
  bool get isHybridProvider => _provider is HybridSaveProvider;

  int get dirtyCount => _dirtyKeys.length;
  bool isDirty(String key) => _dirtyKeys.contains(key);
  bool hasKey(String key) => _cache.containsKey(key);

  // ---- synchronous cache API ----

  /// Read from cache only (never touches storage). Returns [defaultValue] when the key is
  /// absent or the cached value can't be produced as [T]; logs a type-mismatch warning in
  /// the latter case (§7.2). Optionally [decode] a raw cached structure into a model.
  T? get<T>(String key, {T? defaultValue, T Function(Object?)? decode}) {
    if (!_cache.containsKey(key)) return defaultValue;
    final v = _cache[key];
    if (decode != null) return decode(v);
    if (v == null) return defaultValue;
    if (v is T) return v as T;
    _log.warning('SAVE_TYPE_MISMATCH',
        fields: {'key': key, 'cached': v.runtimeType.toString(), 'requested': '$T'});
    return defaultValue;
  }

  /// Write to cache + mark dirty (does not persist).
  void set(String key, Object? data) {
    _cache[key] = data;
    _dirtyKeys.add(key);
    _log.debug('SAVE_WRITE', fields: {'key': key, 'dirty': true});
  }

  // ---- async load/save ----

  /// Load [key] from storage into cache. [fromJson] maps the revived structure to [T].
  Future<T?> loadAsync<T>(String key, T Function(Object? data) fromJson,
      {bool useMainThread = false}) async {
    _throwIfNotInit();
    _loadingKeys.add(key);
    _fire(_onLoadStarted, key);
    try {
      final result = await _provider.loadData(key, useMainThread: useMainThread);
      if (result.success && result.data != null) {
        var data = result.data;
        if (migrate != null && result.metadata != null) {
          data = migrate!(result.metadata!.version, data);
        }
        _cache[key] = data;
        final mapped = fromJson(data);
        if (mapped is Saveable) mapped.onAfterLoad();
        _log.debug('SAVE_READ',
            fields: {'key': key, 'hit': 'disk', 'version': result.metadata?.version});
        _fire2(_onLoadCompleted, key, true);
        _bus.dispatch(LoadCompletedEvent(key, true, null));
        return mapped;
      }
      if (!result.success) {
        _log.error('SAVE_READ_FAIL', fields: {'key': key, 'error': result.error});
      } else {
        _log.debug('SAVE_READ', fields: {'key': key, 'hit': 'miss'});
      }
      _fire2(_onLoadCompleted, key, result.success);
      _bus.dispatch(LoadCompletedEvent(key, result.success, result.error));
      return null;
    } finally {
      _loadingKeys.remove(key);
    }
  }

  /// Return cached value if present, else load it.
  Future<T?> getOrLoadAsync<T>(String key, T Function(Object? data) fromJson,
      {bool useMainThread = false}) async {
    if (_cache.containsKey(key)) {
      _log.debug('SAVE_READ', fields: {'key': key, 'hit': 'cache'});
      return get<T>(key, decode: fromJson);
    }
    return loadAsync<T>(key, fromJson, useMainThread: useMainThread);
  }

  /// Persist the cached value under [key]. (Does not re-mark dirty on failure — §7.3.)
  Future<bool> saveAsync(String key, {bool useMainThread = false}) async {
    _throwIfNotInit();
    if (!_cache.containsKey(key)) {
      _log.warning('SAVE_NO_CACHE', fields: {'key': key});
      return false;
    }
    _savingKeys.add(key);
    _fire(_onSaveStarted, key);
    try {
      final r = await _provider.saveData(key, _cache[key], useMainThread: useMainThread);
      if (r.success) _dirtyKeys.remove(key);
      _fire2(_onSaveCompleted, key, r.success);
      _bus.dispatch(SaveCompletedEvent(key, r.success, r.error));
      return r.success;
    } finally {
      _savingKeys.remove(key);
    }
  }

  /// Set + persist in one call. Re-marks dirty on failure for a later retry (§7.3).
  Future<bool> saveValue(String key, Object? data, {bool useMainThread = false}) async {
    _throwIfNotInit();
    _cache[key] = data;
    _savingKeys.add(key);
    _fire(_onSaveStarted, key);
    try {
      final r = await _provider.saveData(key, data, useMainThread: useMainThread);
      if (r.success) {
        _dirtyKeys.remove(key);
      } else {
        _dirtyKeys.add(key);
      }
      _fire2(_onSaveCompleted, key, r.success);
      _bus.dispatch(SaveCompletedEvent(key, r.success, r.error));
      return r.success;
    } finally {
      _savingKeys.remove(key);
    }
  }

  /// Persist all dirty keys. Does NOT dispatch per-key SaveCompletedEvent (§6); failed keys
  /// simply remain dirty (§7.3).
  Future<bool> saveAllDirty({bool useMainThread = false}) async {
    _throwIfNotInit();
    if (_dirtyKeys.isEmpty) return true;
    final keys = List<String>.of(_dirtyKeys);
    var allSuccess = true;
    for (final key in keys) {
      if (!_cache.containsKey(key)) continue;
      _savingKeys.add(key);
      _fire(_onSaveStarted, key);
      try {
        final r =
            await _provider.saveData(key, _cache[key], useMainThread: useMainThread);
        if (r.success) {
          _dirtyKeys.remove(key);
        } else {
          allSuccess = false;
          _log.warning('SAVE_DIRTY_FAIL', fields: {'key': key, 'error': r.error});
        }
        _fire2(_onSaveCompleted, key, r.success);
      } finally {
        _savingKeys.remove(key);
      }
    }
    _log.info('SAVE_FLUSH', fields: {'remaining': _dirtyKeys.length});
    return allSuccess;
  }

  /// Best-effort flush for app quit/pause. Unity blocks (sync-over-async); a Dart isolate
  /// can't, so this fires the flush without awaiting (§12).
  void saveImmediate() {
    if (!_isInitialized) return;
    if (_dirtyKeys.isEmpty) return;
    saveAllDirty(useMainThread: true).catchError((Object e) {
      _log.error('SAVE_IMMEDIATE_FAIL', error: e);
      return false;
    });
  }

  Future<bool> deleteAsync(String key) async {
    _throwIfNotInit();
    final ok = await _provider.delete(key);
    if (ok) {
      _cache.remove(key);
      _dirtyKeys.remove(key);
    }
    return ok;
  }

  Future<bool> existsAsync(String key) async {
    _throwIfNotInit();
    return _provider.exists(key);
  }

  Future<List<String>> getAllKeysAsync() async {
    _throwIfNotInit();
    return _provider.keys();
  }

  // ---- cloud ----

  Future<SyncResult> syncWithCloud() async {
    _throwIfNotInit();
    if (!_provider.supportsCloud) {
      _log.warning('SAVE_CLOUD_UNSUPPORTED');
      return SyncResult.notSupported();
    }
    await saveAllDirty();
    final r = await _provider.syncWithCloud();
    _bus.dispatch(CloudSyncCompletedEvent(
        r.status, r.uploadedCount, r.downloadedCount, r.hasConflicts));
    return r;
  }

  // ---- utilities ----

  void clearCache() {
    _cache.clear();
    _dirtyKeys.clear();
  }

  void removeFromCache(String key) {
    _cache.remove(key);
    _dirtyKeys.remove(key);
  }

  /// JSON deep-clone via the serializer's prepare/revive pipeline.
  T clone<T>(Object? data, T Function(Object?) fromJson) =>
      fromJson(_serializer.clone(data));

  // ---- hybrid-only explicit backend control (§3.1) ----

  HybridSaveProvider get _hybridOrThrow {
    final p = _provider;
    if (p is! HybridSaveProvider) {
      throw StateError('Requires the Hybrid provider');
    }
    return p;
  }

  Future<bool> saveToFile(String key, Object? data, {bool useMainThread = false}) =>
      _explicitSave(_hybridOrThrow.fileProvider, key, data, useMainThread);

  Future<bool> saveToPlayerPrefs(String key, Object? data) =>
      _explicitSave(_hybridOrThrow.prefsProvider, key, data, true);

  Future<T?> loadFromFile<T>(String key, T Function(Object?) fromJson,
          {bool useMainThread = false}) =>
      _explicitLoad(_hybridOrThrow.fileProvider, key, fromJson, useMainThread);

  Future<T?> loadFromPlayerPrefs<T>(String key, T Function(Object?) fromJson) =>
      _explicitLoad(_hybridOrThrow.prefsProvider, key, fromJson, true);

  Future<bool> _explicitSave(
      SaveProvider p, String key, Object? data, bool useMainThread) async {
    _throwIfNotInit();
    _cache[key] = data;
    _savingKeys.add(key);
    _fire(_onSaveStarted, key);
    try {
      final r = await p.saveData(key, data, useMainThread: useMainThread);
      if (r.success) {
        _dirtyKeys.remove(key);
      } else {
        _dirtyKeys.add(key);
      }
      _fire2(_onSaveCompleted, key, r.success);
      _bus.dispatch(SaveCompletedEvent(key, r.success, r.error));
      return r.success;
    } finally {
      _savingKeys.remove(key);
    }
  }

  Future<T?> _explicitLoad<T>(
      SaveProvider p, String key, T Function(Object?) fromJson, bool useMainThread) async {
    _throwIfNotInit();
    _loadingKeys.add(key);
    _fire(_onLoadStarted, key);
    try {
      final r = await p.loadData(key, useMainThread: useMainThread);
      if (r.success && r.data != null) {
        _cache[key] = r.data;
        final mapped = fromJson(r.data);
        if (mapped is Saveable) mapped.onAfterLoad();
        _fire2(_onLoadCompleted, key, true);
        _bus.dispatch(LoadCompletedEvent(key, true, null));
        return mapped;
      }
      _fire2(_onLoadCompleted, key, r.success);
      _bus.dispatch(LoadCompletedEvent(key, r.success, r.error));
      return null;
    } finally {
      _loadingKeys.remove(key);
    }
  }

  // ---- lifecycle ----

  void shutdown() {
    _cache.clear();
    _dirtyKeys.clear();
    _savingKeys.clear();
    _loadingKeys.clear();
    _isInitialized = false;
  }

  Future<void> dispose() async => _provider.dispose();

  void _throwIfNotInit() {
    if (!_isInitialized) {
      throw StateError('SaveManager not initialized. Wait for SaveSystemReadyEvent.');
    }
  }
}
