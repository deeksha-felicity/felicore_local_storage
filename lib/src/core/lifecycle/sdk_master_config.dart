import '../logging/sdk_logger.dart';
import 'sdk_module.dart';

/// Top-level SDK configuration: global flags + the ordered list of module configs.
/// Port of Unity `SDKMasterConfig` (a plain Dart object instead of a ScriptableObject).
class SdkMasterConfig {
  SdkMasterConfig({
    required this.moduleConfigs,
    this.isProduction = false,
    this.logLevel = LogLevel.info,
    this.enableFileLogging = false,
  });

  /// One config per module. Order is a hint only; the dependency graph drives init.
  final List<SdkModuleConfig> moduleConfigs;

  /// Production mode (prod endpoints, quieter logging).
  final bool isProduction;

  /// Minimum log level (drives `SDKLoggerConfig.minLevel`).
  final LogLevel logLevel;

  final bool enableFileLogging;
}
