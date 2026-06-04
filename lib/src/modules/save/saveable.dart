/// Serialization lifecycle hooks. Port of Unity `ISaveable` (06-save §3.4, §7.6-7.7).
///
/// In the Unity SDK the thread these run on depended on `useMainThread`; in the Dart port
/// everything runs on the single isolate, so both hooks always run on the main isolate.
abstract class Saveable {
  /// Called immediately before serialization — validate/clamp values here.
  void onBeforeSave();

  /// Called immediately after deserialization — apply/recalculate derived data here.
  void onAfterLoad();
}

/// Versioned saveable. Port of Unity `IVersionedSaveable`. `saveVersion` is exposed for the
/// consumer's own migration logic; the module performs no automatic migration (§7.11).
abstract class VersionedSaveable extends Saveable {
  int get saveVersion;
}
