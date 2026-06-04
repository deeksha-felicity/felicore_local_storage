import '../logging/sdk_logger.dart';

/// Type-keyed dependency-injection registry — the port of Unity's `ServiceContainer`.
///
/// Modules share both native plugin instances and service interfaces through here,
/// keyed by the static type `T` (register by the interface type explicitly).
/// Optional integrations gate on [tryResolve] which tolerates "not registered".
/// Single-isolate: no locking needed (01-core-foundation §3, §9).
class ServiceContainer {
  ServiceContainer({SDKLogger? logger})
      : _log = logger ?? SDKLogger.forModule('Core');

  final SDKLogger _log;
  final Map<Type, Object> _services = {};

  void registerInstance<T extends Object>(T instance) {
    _services[T] = instance; // overwrites existing, like the C# version
    _log.debug('SERVICE_REGISTERED', fields: {'type': T.toString()});
  }

  /// Returns the registered instance, or `null` (with a warning) if missing.
  T? resolve<T extends Object>() {
    final v = _services[T];
    if (v == null) {
      _log.warning('SERVICE_MISSING', fields: {'type': T.toString()});
      return null;
    }
    return v as T;
  }

  /// Non-warning lookup for optional dependencies.
  T? tryResolve<T extends Object>() => _services[T] as T?;

  bool isRegistered<T extends Object>() => _services.containsKey(T);

  void unregister<T extends Object>() {
    if (_services.remove(T) != null) {
      _log.debug('SERVICE_UNREGISTERED', fields: {'type': T.toString()});
    }
  }

  void clear() => _services.clear();
}
