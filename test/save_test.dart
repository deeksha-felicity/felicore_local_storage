import 'package:felicore_local_storage/felicore_local_storage.dart';
import 'package:flutter_test/flutter_test.dart';

SaveSerializer _ser({int v = 1, SaveTypeRegistry? reg}) =>
    SaveSerializer(registry: reg, saveVersion: v);

class _Weapon {
  _Weapon(this.dmg);
  final int dmg;
}

class _Potion {
  _Potion(this.heal);
  final int heal;
}

void main() {
  group('SaveManager (cache-first)', () {
    late InMemoryJsonFileStore fileStore;
    late SDKEventBus bus;
    late SaveManager mgr;

    setUp(() async {
      fileStore = InMemoryJsonFileStore();
      bus = SDKEventBus()..setReady();
      final ser = _ser();
      final provider = LocalFileSaveProvider(store: fileStore, serializer: ser);
      await provider.initialize();
      mgr = SaveManager(provider: provider, bus: bus, serializer: ser);
    });

    test('set marks dirty; saveAsync clears dirty and persists', () async {
      mgr.set('player', {'coins': 100});
      expect(mgr.isDirty('player'), isTrue);
      expect(mgr.dirtyCount, 1);
      final ok = await mgr.saveAsync('player');
      expect(ok, isTrue);
      expect(mgr.isDirty('player'), isFalse);
      expect(mgr.dirtyCount, 0);
    });

    test('round-trips across a fresh manager (disk hit + version metadata)', () async {
      await mgr.saveValue('player', {'coins': 250, 'name': 'Ada'});
      final ser2 = _ser();
      final provider2 = LocalFileSaveProvider(store: fileStore, serializer: ser2);
      await provider2.initialize();
      final mgr2 = SaveManager(
          provider: provider2, bus: SDKEventBus()..setReady(), serializer: ser2);
      final loaded = await mgr2.loadAsync<Map<String, dynamic>>(
          'player', (d) => (d as Map).cast<String, dynamic>());
      expect(loaded, {'coins': 250, 'name': 'Ada'});
      final res = await provider2.loadData('player');
      expect(res.metadata!.version, 1);
    });

    test('loadAsync of a missing key returns null (NotFound, success)', () async {
      final loaded = await mgr.loadAsync<Map<String, dynamic>>(
          'missing', (d) => (d as Map).cast<String, dynamic>());
      expect(loaded, isNull);
    });

    test('saveAllDirty flushes every dirty key', () async {
      mgr.set('a', 1);
      mgr.set('b', 2);
      expect(mgr.dirtyCount, 2);
      expect(await mgr.saveAllDirty(), isTrue);
      expect(mgr.dirtyCount, 0);
    });

    test('filename sanitization is collision-free for distinct keys', () async {
      await mgr.saveValue('a/b', 1);
      await mgr.saveValue('a:b', 2);
      final keys = await mgr.getAllKeysAsync();
      expect(keys.toSet(), {'a/b', 'a:b'});
    });

    test('get type-mismatch returns default value (and logs)', () {
      mgr.set('n', 5);
      expect(mgr.get<int>('n'), 5);
      expect(mgr.get<String>('n', defaultValue: 'x'), 'x');
      expect(mgr.get<int>('absent', defaultValue: -1), -1);
    });

    test('deleteAsync removes from storage and cache', () async {
      await mgr.saveValue('k', 1);
      expect(await mgr.existsAsync('k'), isTrue);
      expect(await mgr.deleteAsync('k'), isTrue);
      expect(await mgr.existsAsync('k'), isFalse);
      expect(mgr.hasKey('k'), isFalse);
    });
  });

  group('SaveManager migration', () {
    test('migration hook transforms data based on stored version', () async {
      final fileStore = InMemoryJsonFileStore();
      final ser1 = _ser(v: 1);
      final p1 = LocalFileSaveProvider(store: fileStore, serializer: ser1);
      await p1.initialize();
      final mgr1 = SaveManager(
          provider: p1, bus: SDKEventBus()..setReady(), serializer: ser1, saveVersion: 1);
      await mgr1.saveValue('cfg', {'speed': 5});

      final ser2 = _ser(v: 2);
      final p2 = LocalFileSaveProvider(store: fileStore, serializer: ser2);
      await p2.initialize();
      final mgr2 = SaveManager(
        provider: p2,
        bus: SDKEventBus()..setReady(),
        serializer: ser2,
        saveVersion: 2,
        migrate: (version, data) {
          if (version < 2 && data is Map) return {...data, 'migrated': true};
          return data;
        },
      );
      final loaded = await mgr2.loadAsync<Map<String, dynamic>>(
          'cfg', (d) => (d as Map).cast<String, dynamic>());
      expect(loaded!['speed'], 5);
      expect(loaded['migrated'], isTrue);
    });
  });

  group('Polymorphism (\$type registry)', () {
    test('registry round-trips subtypes', () {
      final reg = SaveTypeRegistry.instance..clearForTest();
      reg.register<_Weapon>('weapon',
          toJson: (w) => {'dmg': w.dmg}, fromJson: (j) => _Weapon(j['dmg'] as int));
      reg.register<_Potion>('potion',
          toJson: (p) => {'heal': p.heal}, fromJson: (j) => _Potion(j['heal'] as int));
      final encoded = reg.encodeList([_Weapon(10), _Potion(25)]);
      expect(encoded[0][r'$type'], 'weapon');
      final decoded = reg.decodeList(encoded);
      expect(decoded[0], isA<_Weapon>());
      expect((decoded[1] as _Potion).heal, 25);
      reg.clearForTest();
    });

    test('SaveManager persists+revives a polymorphic list end-to-end', () async {
      final reg = SaveTypeRegistry.instance..clearForTest();
      reg.register<_Weapon>('weapon',
          toJson: (w) => {'dmg': w.dmg}, fromJson: (j) => _Weapon(j['dmg'] as int));
      final fileStore = InMemoryJsonFileStore();
      final ser = _ser(reg: reg);
      final p = LocalFileSaveProvider(store: fileStore, serializer: ser);
      await p.initialize();
      final mgr = SaveManager(provider: p, bus: SDKEventBus()..setReady(), serializer: ser);
      await mgr.saveValue('inv', [_Weapon(7)]);

      final ser2 = _ser(reg: reg);
      final p2 = LocalFileSaveProvider(store: fileStore, serializer: ser2);
      await p2.initialize();
      final mgr2 =
          SaveManager(provider: p2, bus: SDKEventBus()..setReady(), serializer: ser2);
      final loaded = await mgr2.loadAsync<List>('inv', (d) => d as List);
      expect(loaded!.first, isA<_Weapon>());
      expect((loaded.first as _Weapon).dmg, 7);
      reg.clearForTest();
    });
  });

  group('HybridSaveProvider', () {
    test('saves to file only; loads fall back to prefs', () async {
      final file = InMemoryJsonFileStore();
      final kv = InMemoryKeyValueStore();
      final ser = _ser();
      final hybrid = HybridSaveProvider(
        fileProvider: LocalFileSaveProvider(store: file, serializer: ser),
        prefsProvider: SharedPrefsSaveProvider(store: kv, serializer: ser),
      );
      await hybrid.initialize();

      final prefs = SharedPrefsSaveProvider(store: kv, serializer: ser);
      await prefs.initialize();
      await prefs.saveData('legacy', {'data': 42});

      await hybrid.saveData('fresh', {'data': 1});
      expect(await file.read('fresh.json'), isNotNull);
      expect(kv.getString('save_fresh'), isNull);

      final legacy = await hybrid.loadData('legacy');
      expect(legacy.success, isTrue);
      expect((legacy.data as Map)['data'], 42);
    });
  });
}
