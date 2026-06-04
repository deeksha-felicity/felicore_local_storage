import 'save_result.dart';

/// Storage backend contract. Port of Unity `ISaveProvider` (06-save §3.2). Providers own
/// wrapper build/parse (via the shared SaveSerializer) so each can apply its own formatting.
///
/// `useMainThread` is kept for API parity with Unity but is a no-op in Dart's single isolate
/// (06-save §12).
abstract class SaveProvider {
  String get providerId;
  bool get isInitialized;
  bool get supportsCloud;

  Future<bool> initialize();

  Future<SaveResult> saveData(String key, Object? data, {bool useMainThread = false});

  /// Returns the revived inner data + metadata, or a NotFound / Fail result.
  Future<SaveLoadResult<Object?>> loadData(String key, {bool useMainThread = false});

  Future<bool> delete(String key);
  Future<bool> exists(String key);
  Future<List<String>> keys();

  /// No-op (`notSupported`) for all local providers.
  Future<SyncResult> syncWithCloud() async => SyncResult.notSupported();

  void dispose() {}
}
