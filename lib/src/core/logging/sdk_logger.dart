import 'dart:collection';
import 'dart:io';

/// Severity levels. Ordered: a message is dropped when `level.index < minLevel.index`.
/// Mirrors Unity `LogLevel` plus `verbose` for high-frequency internals.
enum LogLevel { verbose, debug, info, warning, error }

/// One buffered log line.
class LogEntry {
  LogEntry({
    required this.module,
    required this.level,
    required this.code,
    required this.fields,
    required this.timestamp,
    this.error,
    this.stackTrace,
  });

  final String module;
  final LogLevel level;

  /// Stable UPPER_SNAKE event code (e.g. `INIT_OK`, `AD_BLOCKED`). See Logging-Standard.md §7.
  final String code;

  /// Structured payload rendered as `key=value`.
  final Map<String, Object?> fields;
  final DateTime timestamp;
  final Object? error;
  final StackTrace? stackTrace;

  String _levelTag() => switch (level) {
        LogLevel.verbose => 'VERBOSE',
        LogLevel.debug => 'DEBUG',
        LogLevel.info => 'INFO',
        LogLevel.warning => 'WARN',
        LogLevel.error => 'ERROR',
      };

  /// `[FeliCore][<Module>][<LEVEL>] <CODE> key=value …`  (Logging-Standard.md §2)
  @override
  String toString() {
    final sb = StringBuffer('[FeliCore][$module][${_levelTag()}] $code');
    fields.forEach((k, v) => sb.write(' $k=${_format(v)}'));
    if (error != null) sb.write(' error=${_format(error)}');
    return sb.toString();
  }

  static String _format(Object? v) {
    if (v == null) return 'null';
    final s = v.toString();
    return s.contains(' ') ? '"$s"' : s;
  }
}

/// A destination for formatted log lines (console, file, on-screen overlay).
/// Keeping this an interface lets QA builds add a file sink / overlay without
/// touching module code (Logging-Standard.md §4).
abstract class LogSink {
  void write(LogEntry entry);
  Future<void> flush() async {}
}

/// Default sink: prints to the platform console.
class ConsoleLogSink implements LogSink {
  @override
  void write(LogEntry entry) {
    // ignore: avoid_print
    print(entry.toString());
  }

  @override
  Future<void> flush() async {}
}

/// Appends formatted lines to a file (QA "export logs" channel — Logging-Standard.md §4).
/// Buffers writes and flushes on [flush]. Construct with a path; the host typically builds
/// `Logs/sdk_log_<ts>.txt` under the app-support dir via `path_provider`.
class FileLogSink implements LogSink {
  FileLogSink(this.file);
  final File file;
  final StringBuffer _pending = StringBuffer();

  @override
  void write(LogEntry entry) => _pending.writeln(entry.toString());

  @override
  Future<void> flush() async {
    if (_pending.isEmpty) return;
    final chunk = _pending.toString();
    _pending.clear();
    try {
      await file.writeAsString(chunk, mode: FileMode.append, flush: true);
    } catch (_) {
      // never break logging on IO failure
    }
  }
}

/// Tagged, level-filtered logger with an in-memory ring buffer and pluggable sinks.
///
/// One [SDKLogger] instance per module is created via [SDKLogger.forModule] so every
/// line is tagged and filterable (`grep "[Ads]"`). The shared config (min level,
/// per-module overrides, sinks, ring buffer) lives in [SDKLoggerConfig].
class SDKLogger {
  SDKLogger._(this.module, this._config);

  final String module;
  final SDKLoggerConfig _config;

  /// Returns a logger scoped to [module]. Cheap; create freely.
  factory SDKLogger.forModule(String module, {SDKLoggerConfig? config}) =>
      SDKLogger._(module, config ?? SDKLoggerConfig.shared);

  bool _enabled(LogLevel level) {
    final min = _config.levelFor(module);
    return level.index >= min.index;
  }

  void log(
    LogLevel level,
    String code, {
    Map<String, Object?> fields = const {},
    Object? error,
    StackTrace? stackTrace,
  }) {
    if (!_enabled(level)) return;
    final entry = LogEntry(
      module: module,
      level: level,
      code: code,
      fields: fields,
      timestamp: DateTime.now().toUtc(),
      error: error,
      stackTrace: stackTrace,
    );
    _config._record(entry);
  }

  /// Start a profiling scope; dispose it (or `end()`) to record elapsed ms.
  /// Port of Unity `SDKLogger.StartProfiling` (01-core-foundation §3.11-3.12).
  ProfilingScope? startProfiling(String section) =>
      _config.profilingEnabled ? ProfilingScope._(section, _config) : null;

  void verbose(String code, {Map<String, Object?> fields = const {}}) =>
      log(LogLevel.verbose, code, fields: fields);
  void debug(String code, {Map<String, Object?> fields = const {}}) =>
      log(LogLevel.debug, code, fields: fields);
  void info(String code, {Map<String, Object?> fields = const {}}) =>
      log(LogLevel.info, code, fields: fields);
  void warning(String code,
          {Map<String, Object?> fields = const {}, Object? error}) =>
      log(LogLevel.warning, code, fields: fields, error: error);
  void error(String code,
          {Map<String, Object?> fields = const {},
          Object? error,
          StackTrace? stackTrace}) =>
      log(LogLevel.error, code,
          fields: fields, error: error, stackTrace: stackTrace);
}

/// Shared logger configuration + ring buffer. Mirrors the Unity SDKLogger's
/// buffer (cap 1000) and level filter, driven by `SDKMasterConfig.logLevel`.
class SDKLoggerConfig {
  SDKLoggerConfig({
    this.minLevel = LogLevel.info,
    Map<String, LogLevel>? moduleOverrides,
    List<LogSink>? sinks,
    this.bufferCap = 1000,
    this.profilingEnabled = false,
    this.crashCallback,
  })  : _moduleOverrides = moduleOverrides ?? {},
        sinks = sinks ?? [ConsoleLogSink()];

  /// Enables [SDKLogger.startProfiling] scopes.
  bool profilingEnabled;

  /// Invoked for every ERROR-level entry that carries a non-null `error` — route to
  /// Crashlytics/Sentry here. Port of Unity `SetCrashReportingCallback`.
  void Function(Object error, StackTrace? stack)? crashCallback;

  final Map<String, ProfilingData> _profiling = {};
  Map<String, ProfilingData> get profilingData => Map.unmodifiable(_profiling);
  void clearProfilingData() => _profiling.clear();

  void recordProfiling(String section, double ms) {
    final d = _profiling.putIfAbsent(section, () => ProfilingData(section));
    d._record(ms);
  }

  /// The process-wide default config used by `SDKLogger.forModule` when none is passed.
  static SDKLoggerConfig shared = SDKLoggerConfig();

  /// Global minimum level (from `SDKMasterConfig.logLevel`).
  LogLevel minLevel;

  /// Per-module level overrides — bump one SDK to DEBUG without raising global noise.
  final Map<String, LogLevel> _moduleOverrides;

  final List<LogSink> sinks;
  final int bufferCap;

  final ListQueue<LogEntry> _buffer = ListQueue<LogEntry>();

  LogLevel levelFor(String module) => _moduleOverrides[module] ?? minLevel;

  void setModuleLevel(String module, LogLevel level) =>
      _moduleOverrides[module] = level;

  void _record(LogEntry entry) {
    _buffer.addLast(entry);
    while (_buffer.length > bufferCap) {
      _buffer.removeFirst();
    }
    for (final sink in sinks) {
      try {
        sink.write(entry);
      } catch (_) {
        // A failing sink must never break logging.
      }
    }
    // Route fatal errors to crash reporting (01-core-foundation §7.13).
    if (entry.level == LogLevel.error && entry.error != null && crashCallback != null) {
      try {
        crashCallback!(entry.error!, entry.stackTrace);
      } catch (_) {}
    }
  }

  /// Snapshot of buffered entries (newest last). Used by the export/overlay.
  List<LogEntry> get buffer => List.unmodifiable(_buffer);

  /// Renders the whole buffer to text for "Share/Export logs" (Logging-Standard.md §4).
  String exportToString() => _buffer.map((e) => e.toString()).join('\n');

  void clear() => _buffer.clear();

  Future<void> flush() async {
    for (final s in sinks) {
      await s.flush();
    }
  }
}

/// A disposable timing scope. Records elapsed ms into the logger's profiling table on
/// [end]/dispose. Port of Unity `ProfilingScope` (01-core-foundation §3.12).
class ProfilingScope {
  ProfilingScope._(this._section, this._config) : _sw = Stopwatch()..start();
  final String _section;
  final SDKLoggerConfig _config;
  final Stopwatch _sw;
  bool _ended = false;

  void end() {
    if (_ended) return;
    _ended = true;
    _sw.stop();
    _config.recordProfiling(_section, _sw.elapsedMicroseconds / 1000.0);
  }

  void dispose() => end();
}

/// Aggregated profiling stats for one section.
class ProfilingData {
  ProfilingData(this.section);
  final String section;
  int count = 0;
  double totalMs = 0;
  double minMs = double.infinity;
  double maxMs = 0;
  double get averageMs => count == 0 ? 0 : totalMs / count;

  void _record(double ms) {
    count++;
    totalMs += ms;
    if (ms < minMs) minMs = ms;
    if (ms > maxMs) maxMs = ms;
  }
}
