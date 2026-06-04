import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Abstraction over PlayerPrefs-style key/value storage (`shared_preferences`).
/// Injected so Save/Session/etc. logic stays unit-testable with [InMemoryKeyValueStore].
abstract class KeyValueStore {
  String? getString(String key);
  Future<void> setString(String key, String value);
  bool containsKey(String key);
  Future<void> remove(String key);
}

/// `shared_preferences`-backed store. Call [load] once during bootstrap.
class SharedPrefsKeyValueStore implements KeyValueStore {
  SharedPrefsKeyValueStore(this._prefs);
  final SharedPreferences _prefs;

  static Future<SharedPrefsKeyValueStore> load() async =>
      SharedPrefsKeyValueStore(await SharedPreferences.getInstance());

  @override
  bool containsKey(String key) => _prefs.containsKey(key);
  @override
  String? getString(String key) => _prefs.getString(key);
  @override
  Future<void> remove(String key) => _prefs.remove(key);
  @override
  Future<void> setString(String key, String value) => _prefs.setString(key, value);
}

/// Tamper-resistant store backed by `flutter_secure_storage` — the Flutter substitute for
/// Unity's AntiCheat-Toolkit ObscuredPrefs. Values are OS-encrypted (Keychain / Keystore).
/// [load] reads all keys into a cache so [getString] stays synchronous (matching the
/// [KeyValueStore] contract); writes are write-through.
class SecureKeyValueStore implements KeyValueStore {
  SecureKeyValueStore(this._storage, this._cache);
  final FlutterSecureStorage _storage;
  final Map<String, String> _cache;

  static Future<SecureKeyValueStore> load(
      {FlutterSecureStorage storage = const FlutterSecureStorage()}) async {
    final all = await storage.readAll();
    return SecureKeyValueStore(storage, Map<String, String>.of(all));
  }

  @override
  bool containsKey(String key) => _cache.containsKey(key);
  @override
  String? getString(String key) => _cache[key];
  @override
  Future<void> setString(String key, String value) async {
    _cache[key] = value;
    await _storage.write(key: key, value: value);
  }

  @override
  Future<void> remove(String key) async {
    _cache.remove(key);
    await _storage.delete(key: key);
  }
}

class InMemoryKeyValueStore implements KeyValueStore {
  final Map<String, String> _data = {};
  @override
  bool containsKey(String key) => _data.containsKey(key);
  @override
  String? getString(String key) => _data[key];
  @override
  Future<void> remove(String key) async => _data.remove(key);
  @override
  Future<void> setString(String key, String value) async => _data[key] = value;
}
