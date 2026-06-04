import '../di/service_container.dart';
import '../events/sdk_event_bus.dart';

/// The shared services a module needs during init: the DI container (to register its
/// service interface and resolve others') and the event bus (to publish/subscribe).
/// Passed into [SdkModule.initialize] — the Dart replacement for Unity's
/// `SDKManager.Instance.Services` static singleton.
class SdkContext {
  SdkContext({required this.services, required this.bus});
  final ServiceContainer services;
  final SDKEventBus bus;
}
