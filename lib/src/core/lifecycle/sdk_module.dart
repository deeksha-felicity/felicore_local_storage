import 'cancellation_token.dart';
import 'sdk_context.dart';
import 'validation_result.dart';

/// Runtime contract for every SDK module. The manager works against this type only.
///
/// Unity had two init flavours (coroutine vs async); the port collapses both into a
/// single `Future`-returning [initialize] (01-core-foundation §12).
abstract class SdkModule {
  /// Set true by the module on successful init.
  bool get isInitialized;

  /// false = exclusive module (must init alone).
  bool get canInitConcurrently => true;

  /// Per-module realtime timeout.
  Duration get initTimeout;

  /// Init body. [context] exposes the DI container + event bus; [config] is the
  /// module's typed config; [token] is signalled on timeout / reinit / shutdown —
  /// check [CancellationToken.isCancellationRequested] at await points for cooperative
  /// early exit.
  Future<void> initialize(
      SdkContext context, SdkModuleConfig config, CancellationToken token);

  /// Called if the app backgrounds while this module is in the initializing state.
  void onPause() {}
  void onResume() {}
  void onDestroy() {}

  /// Fired only on timeout-triggered cancellation, before state becomes timeout.
  void onTimeout() {}
}

/// Whether a dependency must succeed or merely settle.
enum DependencyRequirement { requireSuccess, requireSettled }

/// A declared dependency on another module's config.
class DependencyEntry {
  DependencyEntry(this.config, this.requirement);
  final SdkModuleConfig config;
  final DependencyRequirement requirement;
}

/// Per-module configuration object. Unity used `ScriptableObject`; the port uses plain
/// Dart objects registered programmatically — keep instances stable, dependency matching
/// is by object identity (01-core-foundation §12).
abstract class SdkModuleConfig {
  /// If true, counts toward the required set; gameplay waits on
  /// `RequiredModulesReadyEvent`.
  bool get blocksGameStart => false;

  /// Declared dependencies controlling dispatch order + failure cascade.
  List<DependencyEntry> get dependencies => const [];

  /// Validate field VALUES (not the graph).
  ValidationResult validate() => ValidationResult.valid;

  /// Create the module instance. Must not return null.
  SdkModule createModule();
}
