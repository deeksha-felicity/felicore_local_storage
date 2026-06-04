import 'dart:async';

import '../di/service_container.dart';
import '../events/core_events.dart';
import '../events/event_bus_tracer.dart';
import '../events/sdk_event_bus.dart';
import '../logging/sdk_logger.dart';
import 'cancellation_token.dart';
import 'module_state.dart';
import 'sdk_context.dart';
import 'sdk_master_config.dart';
import 'sdk_module.dart';

class _ModuleRecord {
  _ModuleRecord(this.config, this.module);
  final SdkModuleConfig config;
  final SdkModule module;
  ModuleInitState state = ModuleInitState.queued;
  CancellationToken token = CancellationToken();
  String get name => module.runtimeType.toString();
}

/// Drives the full module-initialization pipeline: validate → create → order →
/// dispatch under a concurrency cap → per-module timeout → settlement →
/// dependency-failure cascade. Port of Unity `SDKManager`.
///
/// Improvements over the Unity source (per the discrepancy register):
///  - concurrency cap is clamped to >= 1 (Unity's `processorCount/2` could be 0);
///  - the dependency graph is validated at [initialize] time (missing deps + cycles),
///    which the Unity runtime did not do;
///  - dependency-cascade failures emit `SDKModuleSettledEvent` so a settled-keyed
///    progress bar doesn't under-count.
class SDKManager {
  SDKManager({
    required SdkMasterConfig masterConfig,
    SDKEventBus? eventBus,
    int maxConcurrentInitializations = 2,
  })  : _master = masterConfig,
        bus = eventBus ?? SDKEventBus(),
        _maxConcurrent =
            maxConcurrentInitializations < 1 ? 1 : maxConcurrentInitializations {
    SDKLoggerConfig.shared.minLevel = masterConfig.logLevel;
    _log = SDKLogger.forModule('Core');
  }

  final SdkMasterConfig _master;
  final SDKEventBus bus;
  final ServiceContainer services = ServiceContainer();
  late final SDKLogger _log;
  late final SdkContext _context = SdkContext(services: services, bus: bus);
  final int _maxConcurrent;

  final List<_ModuleRecord> _records = [];
  int _currentConcurrent = 0;
  bool _exclusiveActive = false;
  int _requiredCount = 0;
  int _settledRequiredCount = 0;
  bool _isInitialized = false;
  bool _isInitializing = false;
  DateTime? _startTime;
  Completer<void> _doneCompleter = Completer<void>();

  bool get isFullyInitialized => _isInitialized;
  bool get areRequiredModulesReady =>
      _requiredCount > 0 && _settledRequiredCount >= _requiredCount;
  int get requiredModuleCount => _requiredCount;

  /// Awaitable that completes when all modules reach a terminal state.
  Future<void> get whenDone => _doneCompleter.future;

  ModuleInitState moduleState(SdkModuleConfig config) {
    for (final r in _records) {
      if (identical(r.config, config)) return r.state;
    }
    return ModuleInitState.queued;
  }

  bool isModuleInitialized<T extends SdkModule>() =>
      _records.any((r) => r.module is T && r.module.isInitialized);

  /// First module of type [T], or null. (Prefer resolving services from [services].)
  T? module<T extends SdkModule>() {
    for (final r in _records) {
      if (r.module is T) return r.module as T;
    }
    return null;
  }

  /// Tear down all modules and re-run the pipeline. Rejected while initializing.
  /// Port of Unity `SDKManager.Reinitialize` (01-core-foundation §3.8, §7.10).
  void reinitialize() {
    if (_isInitializing) {
      _log.warning('REINIT_WHILE_INITIALIZING');
      return;
    }
    _teardown(); // resets records, services, counters, flags, and the bus
    initialize();
  }

  /// Boot the pipeline. Idempotent guards mirror the spec.
  void initialize() {
    if (_isInitialized) {
      _log.warning('BOOT_ALREADY_INIT');
      return;
    }
    if (_isInitializing) {
      _log.warning('BOOT_ALREADY_INITIALIZING');
      return;
    }
    _isInitializing = true;
    _startTime = DateTime.now();
    if (_doneCompleter.isCompleted) _doneCompleter = Completer<void>();

    bus.setReady(); // flush any pre-ready events
    // Attach the core event tracer so testers see lifecycle events in the log.
    EventBusTracer(bus, logger: _log).attachCore();

    _log.info('BOOT_START', fields: {'modules': _master.moduleConfigs.length});
    _log.info('CONCURRENCY', fields: {'cap': _maxConcurrent});

    // 1. Validate values, create modules, count required.
    for (final config in _master.moduleConfigs) {
      final result = config.validate();
      if (!result.isValid) {
        _log.error('MODULE_VALIDATE',
            fields: {'config': config.runtimeType.toString(), 'errors': result.errors.join('; ')});
        continue; // skip invalid config
      }
      for (final w in result.warnings) {
        _log.warning('MODULE_VALIDATE', fields: {'config': config.runtimeType.toString(), 'warning': w});
      }
      final module = config.createModule();
      final record = _ModuleRecord(config, module);
      _records.add(record);
      if (config.blocksGameStart) _requiredCount++;
    }

    // 2. Validate the dependency graph (missing deps + cycles) — fail fast.
    _validateGraph();

    // 3. Blocking modules first (hint; deps still gate).
    _records.sort((a, b) =>
        (b.config.blocksGameStart ? 1 : 0) - (a.config.blocksGameStart ? 1 : 0));

    _schedule();
    if (_records.isEmpty) _finishIfAllTerminal();
  }

  void _validateGraph() {
    final configToRecord = {for (final r in _records) r.config: r};
    // Missing-dependency detection.
    for (final r in _records) {
      for (final dep in r.config.dependencies) {
        if (!configToRecord.containsKey(dep.config)) {
          _log.error('MODULE_DEP_MISSING', fields: {
            'module': r.name,
            'dep': dep.config.runtimeType.toString(),
          });
        }
      }
    }
    // Cycle detection (DFS).
    final visiting = <SdkModuleConfig>{};
    final visited = <SdkModuleConfig>{};
    bool dfs(SdkModuleConfig c) {
      if (visited.contains(c)) return false;
      if (!visiting.add(c)) return true;
      final rec = configToRecord[c];
      if (rec != null) {
        for (final dep in rec.config.dependencies) {
          if (configToRecord.containsKey(dep.config) && dfs(dep.config)) {
            return true;
          }
        }
      }
      visiting.remove(c);
      visited.add(c);
      return false;
    }

    for (final r in _records) {
      if (dfs(r.config)) {
        _log.error('MODULE_DEP_CYCLE', fields: {'module': r.name});
      }
    }
  }

  void _schedule() {
    for (final record in _records) {
      if (record.state != ModuleInitState.queued) continue;
      if (_currentConcurrent >= _maxConcurrent) break;
      if (!_canDispatch(record)) continue;

      record.state = ModuleInitState.dispatched;
      _currentConcurrent++;
      if (!record.module.canInitConcurrently) _exclusiveActive = true;
      unawaited(_runInit(record));
    }
  }

  bool _canDispatch(_ModuleRecord record) {
    if (_exclusiveActive) return false;
    if (!record.module.canInitConcurrently && _currentConcurrent > 0) {
      return false;
    }
    for (final dep in record.config.dependencies) {
      final depState = _stateOf(dep.config);
      final ok = dep.requirement == DependencyRequirement.requireSuccess
          ? depState.isSuccess
          : depState.isSettled;
      if (!ok) return false;
    }
    return true;
  }

  ModuleInitState _stateOf(SdkModuleConfig config) {
    for (final r in _records) {
      if (identical(r.config, config)) return r.state;
    }
    return ModuleInitState.queued;
  }

  Future<void> _runInit(_ModuleRecord record) async {
    record.state = ModuleInitState.initializing;
    _log.info('MODULE_INIT_START', fields: {
      'module': record.name,
      'blocking': record.config.blocksGameStart,
      'timeout': record.module.initTimeout.inSeconds,
    });
    final started = DateTime.now();
    final token = record.token;
    var timedOut = false;

    final timeoutFuture = Future<void>.delayed(record.module.initTimeout).then((_) {
      if (!record.state.isTerminal &&
          record.state == ModuleInitState.initializing) {
        timedOut = true;
        token.cancel();
      }
    });

    try {
      await Future.any([
        record.module.initialize(_context, record.config, token),
        token.whenCancelled,
      ]);
    } catch (e, st) {
      _log.error('MODULE_INIT_FAIL',
          fields: {'module': record.name}, error: e, stackTrace: st);
    }
    unawaited(timeoutFuture); // let the timer settle harmlessly

    final ms = DateTime.now().difference(started).inMilliseconds;
    _currentConcurrent--;
    if (!record.module.canInitConcurrently) _exclusiveActive = false;

    if (timedOut) {
      try {
        record.module.onTimeout();
      } catch (_) {}
      _log.warning('MODULE_INIT_TIMEOUT',
          fields: {'module': record.name, 'timeout': record.module.initTimeout.inSeconds});
      _settle(record, ModuleInitState.timeout, 'Timeout');
    } else if (record.module.isInitialized) {
      _log.info('MODULE_INIT_OK', fields: {'module': record.name, 'ms': ms});
      _settle(record, ModuleInitState.completed, null);
    } else {
      _log.warning('MODULE_INIT_FAIL', fields: {'module': record.name});
      _settle(record, ModuleInitState.failed, 'Failed');
    }
  }

  void _settle(_ModuleRecord record, ModuleInitState finalState, String? reason) {
    record.state = finalState;
    if (finalState == ModuleInitState.failed ||
        finalState == ModuleInitState.timeout) {
      bus.dispatch(SDKInitializationFailedEvent(
          record.name, reason ?? finalState.name));
    }
    if (record.config.blocksGameStart) {
      _settledRequiredCount++;
      if (_settledRequiredCount == _requiredCount) {
        bus.dispatch(RequiredModulesReadyEvent());
      }
    }
    bus.dispatch(SDKModuleSettledEvent(
      moduleName: record.name,
      state: finalState,
      blocksGameStart: record.config.blocksGameStart,
      settledRequiredCount: _settledRequiredCount,
      totalRequiredCount: _requiredCount,
    ));

    _cascadeBlockedFailures();

    if (_records.every((r) => r.state.isTerminal)) {
      _finishIfAllTerminal();
    } else {
      _schedule();
    }
  }

  /// Fail any queued module whose `requireSuccess` dependency failed/timed out.
  /// Emits both the failed AND settled events (Unity omitted the settled one).
  void _cascadeBlockedFailures() {
    var changed = true;
    while (changed) {
      changed = false;
      for (final record in _records) {
        if (record.state != ModuleInitState.queued) continue;
        final unresolvable = record.config.dependencies.any((dep) =>
            dep.requirement == DependencyRequirement.requireSuccess &&
            (_stateOf(dep.config) == ModuleInitState.failed ||
                _stateOf(dep.config) == ModuleInitState.timeout));
        if (!unresolvable) continue;

        record.state = ModuleInitState.failed;
        changed = true;
        _log.warning('MODULE_DEP_CASCADE_FAIL', fields: {'module': record.name});
        bus.dispatch(
            SDKInitializationFailedEvent(record.name, 'DependencyFailed'));
        if (record.config.blocksGameStart) {
          _settledRequiredCount++;
          if (_settledRequiredCount == _requiredCount) {
            bus.dispatch(RequiredModulesReadyEvent());
          }
        }
        bus.dispatch(SDKModuleSettledEvent(
          moduleName: record.name,
          state: ModuleInitState.failed,
          blocksGameStart: record.config.blocksGameStart,
          settledRequiredCount: _settledRequiredCount,
          totalRequiredCount: _requiredCount,
        ));
      }
    }
  }

  void _finishIfAllTerminal() {
    if (_isInitialized) return;
    if (!_records.every((r) => r.state.isTerminal)) return;
    final ms = DateTime.now().difference(_startTime ?? DateTime.now()).inMilliseconds;
    final completed = _records
        .where((r) => r.state == ModuleInitState.completed)
        .map((r) => r.name)
        .toList();
    _isInitialized = true;
    _isInitializing = false;
    _log.info('SDK_INITIALIZED', fields: {'totalMs': ms, 'completed': completed.length});
    bus.dispatch(SDKInitializedEvent(ms, completed));
    if (!_doneCompleter.isCompleted) _doneCompleter.complete();
  }

  /// Forward app pause/resume to in-flight modules.
  void onApplicationPause(bool paused) {
    if (_isInitialized) return;
    for (final r in _records) {
      if (r.state != ModuleInitState.initializing) continue;
      try {
        paused ? r.module.onPause() : r.module.onResume();
      } catch (_) {}
    }
  }

  void dispose() => _teardown();

  void _teardown({bool clearBus = true}) {
    for (final r in _records) {
      try {
        r.module.onDestroy();
      } catch (_) {}
      r.token.cancel();
    }
    _records.clear();
    services.clear();
    _currentConcurrent = 0;
    _exclusiveActive = false;
    _requiredCount = 0;
    _settledRequiredCount = 0;
    _isInitialized = false;
    _isInitializing = false;
    if (clearBus) bus.clear();
  }
}
