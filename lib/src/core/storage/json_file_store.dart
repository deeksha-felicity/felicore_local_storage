import 'dart:io';
import 'dart:math';

import 'package:path_provider/path_provider.dart';

/// Abstraction over the `persistentDataPath` file area. Used by the RC cache, Save, and
/// the Canon outbox. Kept as an interface so tests use an in-memory impl and core logic
/// stays pure-Dart-testable.
abstract class JsonFileStore {
  Future<String?> read(String fileName);

  /// Atomic write: unique temp file then rename over the target (mirrors the Unity
  /// temp+rename pattern — 06-save §7.6).
  Future<void> write(String fileName, String contents);

  Future<void> delete(String fileName);

  /// File names in the store (excluding `.tmp` temp files).
  Future<List<String>> list();

  /// Delete orphaned `*.tmp` files left by interrupted writes (06-save §7.8).
  Future<void> cleanupTemps();
}

/// Real filesystem-backed store under the app support directory.
class FileJsonFileStore implements JsonFileStore {
  FileJsonFileStore({this.subDirectory});

  /// Optional subfolder (e.g. `canon` for the outbox).
  final String? subDirectory;
  Directory? _dir;
  static final Random _rng = Random();

  Future<Directory> _directory() async {
    if (_dir != null) return _dir!;
    final base = await getApplicationSupportDirectory();
    final dir = subDirectory == null
        ? base
        : Directory('${base.path}/$subDirectory');
    if (!await dir.exists()) await dir.create(recursive: true);
    return _dir = dir;
  }

  Future<File> _file(String name) async =>
      File('${(await _directory()).path}/$name');

  @override
  Future<String?> read(String fileName) async {
    final f = await _file(fileName);
    if (!await f.exists()) return null;
    return f.readAsString();
  }

  @override
  Future<void> write(String fileName, String contents) async {
    final f = await _file(fileName);
    // Unique temp name so concurrent writes of the same key can't corrupt each other (§7.12).
    final token =
        '${DateTime.now().microsecondsSinceEpoch}${_rng.nextInt(1 << 20)}';
    final tmp = File('${f.path}.$token.tmp');
    try {
      await tmp.writeAsString(contents, flush: true);
      if (await f.exists()) await f.delete();
      await tmp.rename(f.path);
    } finally {
      if (await tmp.exists()) {
        try {
          await tmp.delete();
        } catch (_) {}
      }
    }
  }

  @override
  Future<void> delete(String fileName) async {
    final f = await _file(fileName);
    if (await f.exists()) await f.delete();
  }

  @override
  Future<List<String>> list() async {
    final dir = await _directory();
    if (!await dir.exists()) return [];
    return dir
        .listSync()
        .whereType<File>()
        .map((f) => f.uri.pathSegments.last)
        .where((n) => !n.endsWith('.tmp'))
        .toList();
  }

  @override
  Future<void> cleanupTemps() async {
    final dir = await _directory();
    if (!await dir.exists()) return;
    for (final e in dir.listSync().whereType<File>()) {
      if (e.path.endsWith('.tmp')) {
        try {
          await e.delete();
        } catch (_) {}
      }
    }
  }
}

/// In-memory store for unit tests.
class InMemoryJsonFileStore implements JsonFileStore {
  final Map<String, String> _data = {};

  @override
  Future<String?> read(String fileName) async => _data[fileName];

  @override
  Future<void> write(String fileName, String contents) async =>
      _data[fileName] = contents;

  @override
  Future<void> delete(String fileName) async => _data.remove(fileName);

  @override
  Future<List<String>> list() async =>
      _data.keys.where((n) => !n.endsWith('.tmp')).toList();

  @override
  Future<void> cleanupTemps() async =>
      _data.removeWhere((k, _) => k.endsWith('.tmp'));
}
