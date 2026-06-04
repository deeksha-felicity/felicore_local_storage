/// Per-module init state tracked by [SDKManager]. Mirrors Unity `ModuleInitState`.
enum ModuleInitState {
  queued, // waiting for dependencies
  dispatched, // init scheduled, not yet running
  initializing, // initialize() running
  completed, // finished with isInitialized == true
  failed, // finished with isInitialized == false, or dependency cascade
  timeout, // exceeded initTimeout
}

extension ModuleInitStateX on ModuleInitState {
  bool get isTerminal =>
      this == ModuleInitState.completed ||
      this == ModuleInitState.failed ||
      this == ModuleInitState.timeout;

  /// Satisfies a `RequireSettled` dependency.
  bool get isSettled => isTerminal;

  /// Satisfies a `RequireSuccess` dependency.
  bool get isSuccess => this == ModuleInitState.completed;
}
