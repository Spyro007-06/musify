# Musify for Android

A signed APK that opens https://musify-adv.vercel.app full screen in the phone's own Chrome (a
[Trusted Web Activity](https://developer.chrome.com/docs/android/trusted-web-activity)). Website deploys
show up in the app by themselves. Rebuild it only when something in this folder changes: name, icon, colors,
site address, permissions, icon shortcuts.

The website serves it at `/musify.apk` (`frontend/public/musify.apk`). Its login page and Settings now link to the new app in `mobile/` instead.

## Build

Needs JDK 17+ and the Android SDK (platform 36.1). Set `sdk.dir` in `android/local.properties`.

1. Raise `versionCode` and `versionName` in `app/build.gradle`.
2. Run `./gradlew publishApk`. It builds, signs and copies the APK to `frontend/public/musify.apk`.
3. Commit the APK and deploy the site.

If Gradle on Windows stops with "Unable to establish loopback connection", set
`JAVA_TOOL_OPTIONS=-Djdk.net.unixdomain.tmpdir=<a short folder path that exists>`.

## Signing key

`musify.jks` and `keystore.properties` (`password=…`) are in `musify-android-signing/`, next to the repo folder
and never in it. **Back them up.** Without that key, installed phones refuse updates and people have to uninstall first.

The key's SHA-256 fingerprint is in `frontend/public/.well-known/assetlinks.json`. If it doesn't match, or the site's
address changes, the app shows Chrome's address bar.
