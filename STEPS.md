# Exact steps — test Local Storage & ship it as a package

The package already exists at `felicore_local_storage/` (sibling to `Felicore/`, which is
untouched). Run these on your machine (Flutter SDK required — not available in this sandbox).

## 1. Get dependencies

```bash
cd felicore_local_storage
flutter pub get
```

## 2. Static-analyze the package

```bash
flutter analyze
```

Expect no errors (only the 3 plugin deps: path_provider, shared_preferences,
flutter_secure_storage).

## 3. Run the unit tests

```bash
flutter test
```

These are the Save tests, re-pointed at the new package — they use in-memory stores, so no
device is needed.

## 4. Test it on a real Flutter app (the bundled example)

```bash
cd example
flutter pub get
flutter run            # pick a device/emulator
```

Tap **+10 coins → Save**, kill and relaunch the app, tap **Load** — the coins persist.
Watch the console for `[FeliCore][Save]` log lines (`SAVE_BACKEND`, `SAVE_WRITE`, `SAVE_READ`).

### Or test it inside your game project

In the game's `pubspec.yaml`:

```yaml
dependencies:
  felicore_local_storage:
    path: ../felicore_local_storage   # adjust the relative path
```

Then `flutter pub get`, and boot it as shown in `README.md` / `example/lib/main.dart`.

## 5. Ship it as a package

Pick the distribution that fits your team:

**a) Git dependency (fastest for internal use)**
```bash
cd felicore_local_storage
git init && git add . && git commit -m "felicore_local_storage v0.1.0"
git tag v0.1.0 && git remote add origin <repo-url> && git push -u origin main --tags
```
Consumers add:
```yaml
dependencies:
  felicore_local_storage:
    git:
      url: <repo-url>
      ref: v0.1.0
```

**b) Private/internal pub registry or pub.dev**
Remove the `# publish_to: none` comment guard (or set a private host), then:
```bash
flutter pub publish --dry-run   # validate
flutter pub publish             # publish
```

## Notes

- `Felicore/` (all SDKs) is unchanged — this is a separate, parallel package "for now".
- The package is a **copy** of the Core slice Save needs (`events / lifecycle / di / logging /
  storage`) + `modules/save`. If you edit Save in either place, sync the other until they're
  reunited behind a shared dependency.
- For the **secure** backend, swap `kvStore: await SecureKeyValueStore.load()` and set
  `primaryProvider: SaveProviderType.sharedPrefs`.
