/// FeliCore Local Storage — standalone Save SDK (FeliGrid › Local Storage).
///
/// Ships the FeliCore module lifecycle (so it boots exactly like inside the full SDK)
/// plus the Save module: typed persistence over local-file, shared-prefs, hybrid and
/// secure backends. Extracted from the `felicore` package; no Firebase/ads/etc. deps.
library felicore_local_storage;

// ---- Core foundation (needed to boot the module) ----
export 'src/core/logging/sdk_logger.dart';

export 'src/core/events/sdk_event.dart';
export 'src/core/events/sdk_event_bus.dart';
export 'src/core/events/core_events.dart';
export 'src/core/events/event_bus_tracer.dart';

export 'src/core/di/service_container.dart';

export 'src/core/lifecycle/cancellation_token.dart';
export 'src/core/lifecycle/validation_result.dart';
export 'src/core/lifecycle/module_state.dart';
export 'src/core/lifecycle/sdk_context.dart';
export 'src/core/lifecycle/sdk_module.dart';
export 'src/core/lifecycle/sdk_master_config.dart';
export 'src/core/lifecycle/sdk_manager.dart';

export 'src/core/storage/json_file_store.dart';
export 'src/core/storage/key_value_store.dart';
export 'src/core/storage/storage_utils.dart';

// ---- Local Storage (Save) ----
export 'src/modules/save/save_config.dart';
export 'src/modules/save/save_module.dart';
export 'src/modules/save/save_manager.dart';
export 'src/modules/save/save_provider.dart';
export 'src/modules/save/save_result.dart';
export 'src/modules/save/save_events.dart';
export 'src/modules/save/save_type_registry.dart';
export 'src/modules/save/saveable.dart';
export 'src/modules/save/save_serializer.dart';
export 'src/modules/save/providers/local_file_save_provider.dart';
export 'src/modules/save/providers/shared_prefs_save_provider.dart';
export 'src/modules/save/providers/hybrid_save_provider.dart';
