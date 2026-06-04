import '../logging/sdk_logger.dart';
import 'core_events.dart';
import 'sdk_event_bus.dart';

/// Subscribes to the core events and logs each one, giving testers a single
/// trace of inter-module communication (Logging-Standard.md §5).
///
/// Feature modules register their own event types; call [traceAll] additions in
/// each module, or subscribe individual types here as they are built. Because the
/// bus is typed, a fully generic "log every event" subscriber isn't possible
/// without per-type registration — so each module wires its events here when added.
class EventBusTracer {
  EventBusTracer(this._bus, {SDKLogger? logger})
      : _log = logger ?? SDKLogger.forModule('Bus');

  final SDKEventBus _bus;
  final SDKLogger _log;

  /// Attach tracers for the core lifecycle events. Feature phases extend this.
  void attachCore() {
    _bus.subscribe<SDKModuleSettledEvent>((e) => _log.debug('EVT_PUBLISH',
        fields: {
          'type': 'SDKModuleSettledEvent',
          'module': e.moduleName,
          'state': e.state.name,
          'settled': '${e.settledRequiredCount}/${e.totalRequiredCount}',
        }));
    _bus.subscribe<RequiredModulesReadyEvent>(
        (e) => _log.debug('EVT_PUBLISH', fields: {'type': 'RequiredModulesReadyEvent'}));
    _bus.subscribe<SDKInitializedEvent>((e) => _log.debug('EVT_PUBLISH', fields: {
          'type': 'SDKInitializedEvent',
          'ms': e.initializationTimeMs,
          'modules': e.initializedModules.length,
        }));
    _bus.subscribe<SDKInitializationFailedEvent>((e) => _log.debug('EVT_PUBLISH',
        fields: {
          'type': 'SDKInitializationFailedEvent',
          'module': e.failedModule,
          'reason': e.reason,
        }));
  }
}
