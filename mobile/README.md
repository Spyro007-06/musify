# Musify for Android, in Flutter

A native app on the same backend and accounts as the website. It installs next to the current app in `android/`
(`app.vercel.musify_adv.beta`) until it replaces it. The order of work and the risks are in `tasks/plan.md`.

It does what the website does on a phone, plus swipes and a home-screen widget. Still only on the website: Listen
Together, the DJ, release alerts, profile photos, importing a playlist from a pasted list or screenshots, and the cards
to share from Stats and Wrapped.

## Run and test

Needs Flutter 3.47.2 and the Android SDK.

```bash
flutter pub get
flutter analyze
flutter test
flutter run                    # against the live backend
```

To try it without a real account, start the stand-in for the backend. It keeps accounts, likes, playlists and history
in memory, makes up what the AI would say, and gets search, albums, artists and lyrics from the live site:

```bash
dart run test/fake_backend.dart
flutter run --dart-define=API=http://10.0.2.2:8787/api    # 10.0.2.2 is this computer, seen from the emulator
```

## Publish a version

The website offers the APK on Android phones, on its login page and in Settings. The file itself is on GitHub Releases.

1. Raise the version in `pubspec.yaml` (both parts, `0.2.0` and `+2`) and in `lib/api.dart`.
2. Build it. The APK is for real phones; on an emulator use `flutter run`.

   ```bash
   flutter build apk --release --target-platform android-arm64,android-arm
   cp build/app/outputs/flutter-apk/app-release.apk build/musify-beta.apk
   ```

3. Check its key. The SHA-256 has to be the one in `frontend/public/.well-known/assetlinks.json`, or phones refuse the
   update. The key is the current app's (see `android/README.md`); a computer without it uses its own debug key.

   ```bash
   apksigner verify --print-certs build/musify-beta.apk
   ```

4. Put it on GitHub Releases.

   ```bash
   gh release create app-0.2.0 build/musify-beta.apk --title "Musify for Android 0.2.0"
   ```

5. Last, set the version in `frontend/public/musify-beta.json` and deploy the website. `/musify-beta.apk` then leads to
   the new release, and Home in the installed apps says that it's ready.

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
| `lib/screens/login.dart` | Login, sign-up and the three pages of the password reset |
| `lib/router.dart`, `lib/screens/` | The website's addresses, and a screen for each |
| `lib/widgets/swipe.dart` | Sideways swipes on song rows, the queue, the mini player and the cover |
| `lib/phone.dart`, `android/…/Phone.kt` | Android's share sheet, how fast the connection is, and what logging out clears outside the app |
| `android/…/HeadsetKeys.kt` | Fixes what audio_service makes of headset buttons, and tells the widget what plays |
| `android/…/SongWidget.kt` | The home-screen widget (Android 9 and later) |
