import '../lifecycle/module_state.dart';
import 'sdk_event.dart';

/// Fired after every module has reached a terminal state. (01-core-foundation §6)
class SDKInitializedEvent extends SdkEvent {
  SDKInitializedEvent(this.initializationTimeMs, this.initializedModules);
  final int initializationTimeMs;
  final List<String> initializedModules;
}

/// Fired when a module settles Failed/Timeout, or a dependency cascade fails it.
class SDKInitializationFailedEvent extends SdkEvent {
  SDKInitializationFailedEvent(this.failedModule, this.reason);
  final String failedModule;

  /// One of `Failed` / `Timeout` / `LifecycleCancelled` / `DependencyFailed`.
  final String reason;
}

/// Fired when the last blocking (required) module settles. Gate gameplay on this.
class RequiredModulesReadyEvent extends SdkEvent {}

/// Fired each time any module settles (success/fail/timeout). Drives a loading bar.
class SDKModuleSettledEvent extends SdkEvent {
  SDKModuleSettledEvent({
    required this.moduleName,
    required this.state,
    required this.blocksGameStart,
    required this.settledRequiredCount,
    required this.totalRequiredCount,
  });
  final String moduleName;
  final ModuleInitState state;
  final bool blocksGameStart;
  final int settledRequiredCount;
  final int totalRequiredCount;
}
