import '../../core/lifecycle/sdk_module.dart';
import '../../core/lifecycle/validation_result.dart';
import '../../core/storage/json_file_store.dart';
import '../../core/storage/key_value_store.dart';
import 'providers/hybrid_save_provider.dart';
import 'providers/local_file_save_provider.dart';
import 'providers/shared_prefs_save_provider.dart';
import 'save_module.dart';
import 'save_provider.dart';
import 'save_serializer.dart';

/// Backend selector. `firebaseCloud` is a non-implemented placeholder (§4, §7.1).
enum SaveProviderType { localFile, sharedPrefs, hybrid, firebaseCloud }

/// Cloud conflict strategy — future/unused at runtime (§4).
enum ConflictStrategy { localWins, cloudWins, mostRecent, manual }

/// Config for the Save module. Port of Unity `SaveConfig` (06-save §4). Concrete backends
/// are injected ([fileStore]/[kvStore]) so the module is testable with in-memory stores.
class SaveConfig extends SdkModuleConfig {
  SaveConfig({
    required this.fileStore,
    required this.kvStore,
    this.primaryProvider = SaveProviderType.localFile,
    this.fallbackProvider = SaveProviderType.sharedPrefs,
    this.saveDirectory = 'saves',
    this.fileExtension = '.json',
    this.serializePrivateFields = true,
    this.prettyPrintJson = false,
    this.enableAutoSave = true,
    this.autoSaveInterval = const Duration(seconds: 30),
    this.saveOnPause = true,
    this.saveOnQuit = true,
    this.enableCloudSync = false,
    this.conflictStrategy = ConflictStrategy.mostRecent,
    this.cloudSyncInterval = const Duration(seconds: 60),
    this.saveVersion = 1,
    this.blocking = false,
  });

  final JsonFileStore fileStore;
  final KeyValueStore kvStore;
  final SaveProviderType primaryProvider;
  final SaveProviderType fallbackProvider;
  final String saveDirectory;
  final String fileExtension;

  /// Unity `serializePrivateFields` — no Dart analog (no private-field reflection); kept for
  /// config parity, models must supply explicit toJson/fromJson (§12).
  final bool serializePrivateFields;
  final bool prettyPrintJson;
  final bool enableAutoSave;
  final Duration autoSaveInterval;
  final bool saveOnPause;
  final bool saveOnQuit;
  final bool enableCloudSync; // future/unused
  final ConflictStrategy conflictStrategy; // future/unused
  final Duration cloudSyncInterval; // future/unused
  final int saveVersion;
  final bool blocking;

  @override
  bool get blocksGameStart => blocking;

  @override
  ValidationResult validate() {
    if (saveDirectory.isEmpty) {
      return ValidationResult.fail(['Save directory cannot be empty']);
    }
    if (autoSaveInterval.inSeconds < 5) {
      return ValidationResult.fail(['Auto-save interval must be at least 5 seconds']);
    }
    if (primaryProvider == fallbackProvider) {
      return ValidationResult.withWarnings(
          ['Primary and fallback providers are the same']);
    }
    return ValidationResult.valid;
  }

  SaveProvider buildProvider(SaveProviderType type, SaveSerializer serializer) {
    switch (type) {
      case SaveProviderType.localFile:
        return LocalFileSaveProvider(
            store: fileStore,
            serializer: serializer,
            extension: fileExtension,
            prettyPrint: prettyPrintJson);
      case SaveProviderType.sharedPrefs:
        return SharedPrefsSaveProvider(store: kvStore, serializer: serializer);
      case SaveProviderType.hybrid:
        return HybridSaveProvider(
          fileProvider: LocalFileSaveProvider(
              store: fileStore,
              serializer: serializer,
              extension: fileExtension,
              prettyPrint: prettyPrintJson),
          prefsProvider:
              SharedPrefsSaveProvider(store: kvStore, serializer: serializer),
        );
      case SaveProviderType.firebaseCloud:
        throw UnimplementedError('FirebaseCloud save provider is not implemented');
    }
  }

  @override
  SdkModule createModule() => SaveModule();
}
