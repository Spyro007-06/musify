# Musify for Android, in Flutter

A native app on the same backend and accounts as the website. It installs next to the current app in `android/`
(`app.vercel.musify_adv.beta`) until it replaces it. The order of work and the risks are in `tasks/plan.md`.

It has login and sign-up, a simple Home, search, albums, artists, liked songs, playlists to play, the player with its
queue, and downloads. Everything else is still only on the website.

## Run and test

Needs Flutter 3.47.2 and the Android SDK.

```bash
flutter pub get
flutter analyze
flutter test
flutter run                    # against the live backend
```

To try it without a real account, start the stand-in for the backend. It keeps accounts, likes and history in memory
and gets search, albums and artists from the live site:

```bash
dart run test/fake_backend.dart
flutter run --dart-define=API=http://10.0.2.2:8787/api    # 10.0.2.2 is this computer, seen from the emulator
```

## Build

```bash
flutter build apk --release --target-platform android-arm64,android-arm
```

The APK is in `build/app/outputs/flutter-apk/`. It is for real phones; on an emulator use `flutter run`. It is signed
with this computer's debug key, so it's only for trying out: an APK built on another computer can't update it. The real
key comes in the last phase of the plan.

If Gradle on Windows stops with "Unable to establish loopback connection", set
`JAVA_TOOL_OPTIONS=-Djdk.net.unixdomain.tmpdir=<a short folder path that exists>`.

## Where things are

| File | What it does |
|---|---|
| `lib/api.dart` | Requests, and the login that renews itself. The rules of `frontend/lib/api/client.ts` |
| `lib/play_queue.dart` | What plays next. The rules of `frontend/stores/player-store.ts` |
| `lib/player.dart` | Playing, crossfade, lost connections, listening history, notification controls |
| `lib/engine.dart` | The two players that take turns, and Android's sound |
| `lib/downloads.dart` | Songs saved on the phone |
| `lib/app.dart` | What all screens share: answers from the backend, likes, messages |
| `lib/router.dart`, `lib/screens/` | The website's addresses, and a screen for each |
| `android/…/HeadsetKeys.kt` | Fixes what audio_service makes of headset buttons |
