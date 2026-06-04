import 'dart:async';

import '../../core/lifecycle/cancellation_token.dart';
import '../../core/lifecycle/sdk_context.dart';
import '../../core/lifecycle/sdk_module.dart';
import '../../core/logging/sdk_logger.dart';
import 'save_config.dart';
import 'save_events.dart';
import 'save_manager.dart';
import 'save_serializer.dart';
import 'save_type_registry.dart';

/// Save module lifecycle: provider selection (with fallback), build [SaveManager], register
/// it, start the auto-save loop (skipping when a save is already in flight), and flush on
/// pause/quit. Port of Unity `SaveModule` (06-save §7.1, §7.4, §7.5, §11).
///
/// Save-on-pause is driven by [onAppPause]; the host app forwards `AppLifecycleState.paused`
/// from a `WidgetsBindingObserver` (kept out of Core to avoid a widgets dependency).
class SaveModule extends SdkModule {
  final SDKLogger _log = SDKLogger.forModule('Save');
  SaveManager? _manager;
  SaveConfig? _config;
  Timer? _autoSaveTimer;
  SdkContext? _ctx;

  bool _initialized = false;
  @override
  bool get isInitialized => _initialized;
  @override
  Duration get initTimeout => const Duration(seconds: 10);

  SaveManager? get manager => _manager;

  @override
  Future<void> initialize(
      SdkContext context, SdkModuleConfig config, CancellationToken token) async {
    final cfg = config as SaveConfig;
    _config = cfg;
    _ctx = context;

    final serializer =
        SaveSerializer(registry: SaveTypeRegistry.instance, saveVersion: cfg.saveVersion);

    var provider = cfg.buildProvider(cfg.primaryProvider, serializer);
    var ready = await provider.initialize();
    if (!ready && cfg.primaryProvider != cfg.fallbackProvider) {
      _log.warning('SAVE_FALLBACK',
          fields: {'from': cfg.primaryProvider.name, 'to': cfg.fallbackProvider.name});
      provider.dispose();
      provider = cfg.buildProvider(cfg.fallbackProvider, serializer);
      ready = await provider.initialize();
    }
    if (!ready) {
      _log.error('SAVE_NO_PROVIDER');
      return; // stays uninitialized → module fails
    }
    if (token.isCancellationRequested) return;
    _log.info('SAVE_BACKEND', fields: {'provider': provider.providerId});

    _manager = SaveManager(
      provider: provider,
      bus: context.bus,
      serializer: serializer,
      saveVersion: cfg.saveVersion,
    );
    context.services.registerInstance<SaveManager>(_manager!);

    if (cfg.enableAutoSave) {
      _autoSaveTimer = Timer.periodic(cfg.autoSaveInterval, (_) => _autoSave());
    }

    _initialized = true;
    context.bus.dispatch(SaveSystemReadyEvent());
  }

  void _autoSave() {
    final mgr = _manager;
    if (mgr == null) return;
    if (mgr.isSaving) {
      _log.debug('SAVE_AUTOSAVE_SKIP', fields: {'reason': 'save_in_progress'});
      return; // skip overlap (§7.4)
    }
    if (mgr.dirtyCount == 0) return;
    _log.debug('SAVE_AUTOSAVE', fields: {'count': mgr.dirtyCount});
    _ctx?.bus.dispatch(AutoSaveTriggeredEvent(mgr.dirtyCount));
    mgr.saveAllDirty(); // fire-and-forget (§7.4)
  }

  /// Call from the host's `WidgetsBindingObserver` on pause.
  void onAppPause() {
    if (!_initialized || _config?.saveOnPause != true) return;
    _log.info('SAVE_ON_PAUSE');
    _manager?.saveImmediate();
  }

  @override
  void onDestroy() {
    if (_initialized && _config?.saveOnQuit == true) {
      _log.info('SAVE_ON_QUIT');
      _manager?.saveImmediate();
    }
    _autoSaveTimer?.cancel();
    _manager?.dispose();
    _manager?.shutdown();
  }
}
