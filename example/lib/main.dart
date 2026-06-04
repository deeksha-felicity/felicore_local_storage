// Example app for felicore_local_storage — boots the Save SDK and does a save/load
// round-trip you can watch on screen and in the logs.
import 'package:felicore_local_storage/felicore_local_storage.dart';
import 'package:flutter/material.dart';

late final SDKManager _sdk;
late final SaveManager _save;

Future<void> _boot() async {
  WidgetsFlutterBinding.ensureInitialized();

  final saveConfig = SaveConfig(
    fileStore: FileJsonFileStore(subDirectory: 'saves'),
    kvStore: await SharedPrefsKeyValueStore.load(),
    primaryProvider: SaveProviderType.localFile,
    fallbackProvider: SaveProviderType.sharedPrefs,
    blocking: true,
    // For tamper-resistant storage instead:
    //   kvStore: await SecureKeyValueStore.load(),
    //   primaryProvider: SaveProviderType.sharedPrefs,
  );

  _sdk = SDKManager(
    masterConfig: SdkMasterConfig(
      logLevel: LogLevel.debug, // emits [FeliCore][Save] log lines for verification
      moduleConfigs: [saveConfig], // ONLY Local Storage
    ),
  )..initialize();
  await _sdk.whenDone;

  _save = _sdk.services.resolve<SaveManager>()!;
}

void main() async {
  await _boot();
  runApp(const _App());
}

class _App extends StatefulWidget {
  const _App();
  @override
  State<_App> createState() => _AppState();
}

class _AppState extends State<_App> {
  int _coins = 0;
  String _status = 'No save loaded yet';

  Future<void> _saveGame() async {
    _save.set('player', {'coins': _coins, 'savedAt': DateTime.now().toIso8601String()});
    final ok = await _save.saveAsync('player');
    setState(() => _status = ok ? 'Saved coins=$_coins' : 'Save FAILED');
  }

  Future<void> _loadGame() async {
    final data = await _save.loadAsync<Map<String, dynamic>>(
        'player', (d) => (d as Map).cast<String, dynamic>());
    setState(() {
      if (data == null) {
        _status = 'No save on disk';
      } else {
        _coins = data['coins'] as int;
        _status = 'Loaded coins=$_coins (savedAt ${data['savedAt']})';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        appBar: AppBar(title: const Text('FeliCore Local Storage demo')),
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text('Coins: $_coins', style: const TextStyle(fontSize: 28)),
              const SizedBox(height: 12),
              ElevatedButton(
                  onPressed: () => setState(() => _coins += 10),
                  child: const Text('+10 coins')),
              const SizedBox(height: 24),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                ElevatedButton(onPressed: _saveGame, child: const Text('Save')),
                const SizedBox(width: 16),
                ElevatedButton(onPressed: _loadGame, child: const Text('Load')),
              ]),
              const SizedBox(height: 24),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Text(_status, textAlign: TextAlign.center),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
