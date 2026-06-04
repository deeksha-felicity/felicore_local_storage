/// Result of a save operation. Port of Unity `SaveResult` (06-save §5).
class SaveResult {
  SaveResult._(this.success, this.error, this.timestamp);
  final bool success;
  final String? error;
  final DateTime? timestamp;
  factory SaveResult.ok() => SaveResult._(true, null, DateTime.now().toUtc());
  factory SaveResult.fail(String error) => SaveResult._(false, error, null);
}

/// Result of a load operation. Mirrors Unity `LoadResult<T>` with the key NotFound
/// distinction: NotFound is "successful" with no [metadata]; [fail] is unsuccessful with
/// an [error]. Hybrid uses `metadata != null` to tell a real hit from a NotFound (§5, §7.10).
class SaveLoadResult<T> {
  SaveLoadResult._(this.success, this.data, this.error, this.metadata);
  final bool success;
  final T? data;
  final String? error;
  final SaveMetadata? metadata;

  factory SaveLoadResult.ok(T data, {SaveMetadata? metadata}) =>
      SaveLoadResult._(true, data, null, metadata);
  factory SaveLoadResult.notFound(T? defaultData) =>
      SaveLoadResult._(true, defaultData, null, null);
  factory SaveLoadResult.fail(String error, {T? defaultData}) =>
      SaveLoadResult._(false, defaultData, error, null);
}

/// Metadata recovered from a saved record (version + timestamp + key). Port of Unity
/// `SaveMetadata`.
class SaveMetadata {
  SaveMetadata({required this.version, required this.timestamp, required this.key});
  final int version;
  final DateTime timestamp;
  final String key;
}

/// Cloud-sync status. Port of Unity `SyncStatus` (06-save §5).
enum SyncStatus { synced, partialSync, offline, conflict, failed, notSupported }

/// Result of a cloud sync. Port of Unity `SyncResult`. No local provider supports cloud,
/// so `notSupported()` is what callers see today (§3.1, §7).
class SyncResult {
  SyncResult({
    required this.success,
    required this.status,
    this.uploadedCount = 0,
    this.downloadedCount = 0,
    this.hasConflicts = false,
    this.error,
  });
  final bool success;
  final SyncStatus status;
  final int uploadedCount;
  final int downloadedCount;
  final bool hasConflicts;
  final String? error;

  factory SyncResult.notSupported() =>
      SyncResult(success: false, status: SyncStatus.notSupported);
}
