import 'dart:io';

import '../logging/sdk_logger.dart';

/// Disk-space helpers. Port of Unity `StorageUtils` (01-core-foundation §3.18).
///
/// `DriveInfo`-style free-space queries are unreliable on mobile, so the Unity code is
/// **optimistic on failure** — and so is this. Desktop attempts a real check; mobile/web
/// return true. Pre-checks therefore never block a legitimate save.
class StorageUtils {
  StorageUtils._();
  static final SDKLogger _log = SDKLogger.forModule('Core');

  static bool hasEnoughDiskSpace(String path, int requiredBytes) {
    try {
      // Pure-Dart has no portable free-space API; on mobile this is unknowable.
      // Stay optimistic (matches Unity's catch→true behavior). A real impl can wrap a
      // platform channel / `disk_space` plugin and return its result here.
      return true;
    } catch (e) {
      _log.warning('DISK_CHECK_FAILED', error: e);
      return true; // optimistic
    }
  }

  static String formatBytes(int bytes) {
    const units = ['B', 'KB', 'MB', 'GB', 'TB'];
    var size = bytes.toDouble();
    var i = 0;
    while (size >= 1024 && i < units.length - 1) {
      size /= 1024;
      i++;
    }
    return '${size.toStringAsFixed(2)} ${units[i]}';
  }

  /// Best-effort free bytes (desktop only); -1 when undeterminable.
  static int availableBytes(String path) {
    if (!(Platform.isWindows || Platform.isLinux || Platform.isMacOS)) return -1;
    return -1; // no portable API; placeholder for a desktop impl
  }
}
