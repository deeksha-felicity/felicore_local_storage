# felicore_local_storage

Standalone **Local Storage (Save)** SDK extracted from FeliCore — the FeliGrid "Local Storage"
box, shippable on its own. Typed persistence over **local-file**, **shared-prefs**, **hybrid**
and **secure** backends, booted through the FeliCore module lifecycle so it behaves identically
inside or outside the full SDK.

No Firebase / ads / analytics dependencies — only `path_provider`, `shared_preferences`,
`flutter_secure_storage`.

## Install

```yaml
dependencies:
  felicore_local_storage:
    path: ../felicore_local_storage   # or a git: / hosted ref once published
```

## Use

```dart
import 'package:felicore_local_storage/felicore_local_storage.dart';

// 1) Boot the module (only Local Storage).
final sdk = SDKManager(
  masterConfig: SdkMasterConfig(
    logLevel: LogLevel.debug,
    moduleConfigs: [
      SaveConfig(
        fileStore: FileJsonFileStore(subDirectory: 'saves'),
        kvStore: await SharedPrefsKeyValueStore.load(),
        primaryProvider: SaveProviderType.localFile,
        fallbackProvider: SaveProviderType.sharedPrefs,
        blocking: true,
      ),
    ],
  ),
)..initialize();
await sdk.whenDone;

final save = sdk.services.resolve<SaveManager>()!;

// 2) Save / load.
save.set('player', {'coins': 100});
await save.saveAsync('player');

final player = await save.loadAsync<Map<String, dynamic>>(
    'player', (d) => (d as Map).cast<String, dynamic>());
```

### Backends

| `SaveProviderType` | Backing store | Use for |
|---|---|---|
| `localFile` | JSON files (`path_provider`) | default; large/structured saves |
| `sharedPrefs` | `shared_preferences` | small key/value |
| `hybrid` | file + prefs | file primary, prefs mirror |
| (secure) | pass `SecureKeyValueStore.load()` as `kvStore` + `sharedPrefs` provider | tamper-resistant |

## Verify via logs

Boot at `LogLevel.debug` and read the `[FeliCore][Save]` lines:
`SAVE_BACKEND` (chosen provider), `SAVE_WRITE` / `SAVE_READ hit=disk|cache|miss`, `SAVE_FLUSH`.

## Test

```bash
flutter test
```

## Relationship to the full SDK

This package is a **copy** of the Core foundation slice Save needs
(`events / lifecycle / di / logging / storage`) plus `modules/save`, lifted from the `felicore`
package. The full `Felicore/` project (all SDKs) is unchanged. Keep changes in sync until the
two are reunited behind a shared dependency.
