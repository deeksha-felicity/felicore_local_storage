import '../../core/events/sdk_event.dart';
import 'save_result.dart';

/// Fired once the SaveManager is ready to use.
class SaveSystemReadyEvent extends SdkEvent {}

/// After each single-key save (NOT per-key inside saveAllDirty — 06-save §6).
class SaveCompletedEvent extends SdkEvent {
  SaveCompletedEvent(this.key, this.success, this.error);
  final String key;
  final bool success;
  final String? error;
}

/// After each load (loadAsync / loadFromFile / loadFromPlayerPrefs — §6).
class LoadCompletedEvent extends SdkEvent {
  LoadCompletedEvent(this.key, this.success, this.error);
  final String key;
  final bool success;
  final String? error;
}

/// Each auto-save sweep that finds dirty keys and isn't already saving (§7.4).
class AutoSaveTriggeredEvent extends SdkEvent {
  AutoSaveTriggeredEvent(this.dirtyKeyCount);
  final int dirtyKeyCount;
}

/// After syncWithCloud (§6). Never reached today since no provider supports cloud.
class CloudSyncCompletedEvent extends SdkEvent {
  CloudSyncCompletedEvent(
      this.status, this.uploaded, this.downloaded, this.hasConflicts);
  final SyncStatus status;
  final int uploaded;
  final int downloaded;
  final bool hasConflicts;
}
