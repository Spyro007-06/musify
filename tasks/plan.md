# Musify in Flutter: the plan

Written 25 December 2026, from the web app at commit `73d5d80`. Phases 1 to 5 are built and work on a virtual phone with Android 14. Next is the test on your own phone (task 2). On 26 December 2026 you asked for two things ahead of their turn: resetting a forgotten password (task 4) and the download on the website (task 32). The same day you asked for the website's missing features, swipes and widgets, so most of phases 6 and 7 is built too, in one go. What is still missing stands under each task.

**Goal:** a native Android app that does what the web app does on a phone, keeps playing with the screen off, and finishes downloads by itself.

**How:** a second app in a new `mobile/` folder that uses the same backend. The website keeps working as it is, and iPhone users stay on it. The current Android app (`android/`, the website inside Chrome) keeps working until phase 9, but the website now offers the new one.

## The order

| Phase | What you can do at the end | Why at this point |
| --- | --- | --- |
| 1. Prove playback | Listen for an hour with the screen off, on your own phone | The biggest risk, so it comes before any screen |
| 2. Login and app frame | Log in, stay logged in, move between tabs | Most screens need an account |
| 3. Player | Queue, shuffle, full player, continue where you stopped | You use it every time |
| 4. Find music | Search, albums, artists, a simple Home, play your liked songs and playlists | Enough to use it daily |
| 5. Downloads | Save songs and play them without internet | The web app's weakest spot |
| **Use it for a week** | **Decide: go on, fix first, or stop** | Nothing has been replaced yet |
| 6. Library and playlists | Make and edit playlists, AI playlists | Daily features, low risk |
| 7. Other screens and extras | Full Home, Browse, Discover, settings, lyrics, DJ, stats | Many screens, low risk |
| 8. Sharing and alerts | Shared links, playlist import, Listen Together, release alerts | Alerts need the only database change |
| 9. Replace the current app | Everyone gets the new app as an update | Only when nothing is missing |

Phases 1 to 5 are the first version. They took about 8 hours instead of the guessed 1½, mostly for testing and with two PC crashes in between. At that pace phases 6 to 9 take about two such days, not 3 hours. Your testing comes on top.

## Risks, worst first

| Risk | What it would mean | What the plan does |
| --- | --- | --- |
| **Android stops the music, or Play doesn't bring it back** | The app is worse than the current one. Phone makers close background apps, and [Android 17 mutes apps that play without a proper background service](https://developer.android.com/about/versions/17/changes/bg-audio). The usual Flutter package for this, `audio_service`, has open bug reports: [Play in the notification does nothing](https://github.com/ryanheise/audio_service/issues/1196) (on a Meizu), [a blank screen on reopening](https://github.com/ryanheise/audio_service/issues/1180) (on a Pixel 10), and [a headset's Pause can start paused music](https://github.com/ryanheise/audio_service/issues/1181) | All of it works on a virtual phone with Android 14, where the headset bug did show up; the app now handles headset buttons itself. Your phone decides (task 2). If it fails there, the playback part is written in Kotlin on Google's Media3 player and Flutter keeps the screens |
| **Google's developer verification** | [It reaches every country from January 2027](https://www.helpnetsecurity.com/2026/11/20/android-developer-verification-power-users/), and apps from websites in the months after. People then face extra steps to install an unregistered app. The APK you offer today is affected too | [Register with Google](https://developer.android.com/developer-verification/guides). An open download on the website needs the $25 account with an ID check. The [free account](https://developer.android.com/developer-verification/guides/limited-distribution) covers up to 50 devices, each added with a QR code or link |
| **JioSaavn changes or blocks its unofficial API** | No songs, in the app and on the website | The same risk as today, and one backend fix repairs both. It also rules out the Play Store: [its policy](https://support.google.com/googleplay/android-developer/answer/9888072?hl=en) doesn't allow downloading copyrighted songs without permission |
| **Every change is made twice, for good** | The app and the website drift apart | After each phase, bring over what changed on the website since this plan: `git log 73d5d80.. -- frontend` |
| **Installed apps stay old** | Someone uses a months-old version with today's backend | After the release the backend only adds to its API and never renames or removes. The first public version already says when a newer one is ready |
| **The switch costs people something** | They log in again and download their saved songs again, because Chrome holds both | Say so next to the download link and on the app's first screen |
| **Random sign-outs** | A login key works only once. Two renewals at the same moment, or a crash before the new key is saved, lose the login | Copy the website's rules and test each one (task 3) |
| **Crossfade stutters** | Flutter has no ready-made crossfade: [two players change their volume in small steps](https://github.com/ryanheise/just_audio/issues/815) | Smooth on the virtual phone. Your phone decides (task 2). If it fails there: songs follow each other without a gap, but don't blend |
| **Links open the wrong screen** | [Open bug](https://github.com/ryanheise/audio_service/issues/1179): a link is ignored if the app was swiped away while playing. It affects shared songs, invites and alerts | Solved in task 27, before invites and alerts are built |
| **Listen Together between app and website** | Never tried. Songs could drift apart | Task 29 starts with that test, in both directions |
| **Alerts change the live database** | A mistake there also hits the website | One of the last features. It only adds a table, and is tried on a copy first |

Smaller ones:

- The backend sleeps when nobody uses it and needs up to a minute to wake. The app waits like the website does, and saved songs play without it.
- The APK grows from 0.6 MB to 38 MB. It goes on GitHub Releases, because every version committed to the repo would stay in it forever.
- [Another Flutter music app is also called Musify](https://github.com/gokadzev/Musify), with 4,600 stars on GitHub. It blocks nothing, but people may find the wrong one.
- This PC has 23 GB left on C:, so the build cache is in `D:\gradle-home` (set `GRADLE_USER_HOME` to it before a build).

## Needed from you

| When | What |
| --- | --- |
| Now | The test on your phone (task 2), and its model and Android version |
| Soon, also for today's APK | Pick a Google registration: $25 with an ID check for an open download, or free for up to 50 phones that you add one by one |
| Before task 30 | A free Firebase project, which sends the alerts |

## Rules for every task

- How it should behave comes from the web files named under the task (paths are inside `frontend/`). For the API, trust `Backend/src/routes/`: `API_CONTRACT.md` is out of date.
- Same words, colours and fonts as the website, including the loading, empty and error states.
- A task is done when its own checks pass, `flutter analyze` and `flutter test` are clean, every button has a TalkBack label, and the largest text size cuts nothing off.
- Phases 1 to 5 were built in one go. From phase 6 on: one branch and one pull request per phase, and you try each phase on your phone before the next one starts.
- S is 1 to 2 files, M is 3 to 5. After task 10 most screens don't depend on each other and can be built side by side.

A ticked task is built, has tests, and works on a virtual phone with Android 14 and a test server. What only a real phone or your own account can show is collected in task 2.

## Phase 1: Prove playback

- [x] **1. Bare player** (M). The Flutter project with one screen: today's trending songs, played by two players that crossfade, with controls in the notification, on the lock screen and on a headset. It needs no login.
  - From: `lib/audio/audio-engine.ts`, `hooks/use-audio.ts`
  - Already checked: the song server accepts a native player at 320, 160 and 96 kbps, also from the middle of a song (tried on one song).
  - Done when: it plays on emulators with Android 14 and 17 (only 14 is on this PC), `mobile/` has a CI check like the website and backend have, and the APK size is noted here (38 MB). Android 17 is still untried, and the CI check first runs when this is pushed.
- [ ] **2. Test on your phone** (after 1). Done when all of this works with the screen off:
  - An hour of music with a 6-second crossfade, without a stop or a stutter.
  - After a 30-minute pause, Play works from the lock screen, the notification and a headset.
  - A call pauses the music and it comes back afterwards. Unplugging the headphones pauses it.
  - With the music already paused, taking out an earbud doesn't start it.
  - Swiped away, the app keeps playing. Reopened, it shows the right song.
  - Also, with your own account: you can log in, and an account made in the app works on the website.
  - A like, a follow and a song you heard in the app show on the website, the song once. A song played on the website shows in the app after pulling down to refresh.
  - Your liked songs and playlists match the website, and the longest one scrolls smoothly.

**Gate:** if everything passes, go on. If something fails and can't be fixed in the package, write the playback part in Kotlin on Media3 and repeat the test. If that fails too, stop here: the website and the current app are as they were.

## Phase 2: Login and app frame

- [x] **3. Connection and session** (M, after 2). Cookies, CSRF tokens, renewing the login, waiting for a sleeping backend.
  - From: `lib/api/client.ts`, `lib/auth/csrf.ts`, `components/providers/app-providers.tsx`
  - Checked: the website's address (see Choices) also answers login requests from outside a browser. A login with a real account is part of task 2.
  - Done when: tests show that ten requests with an expired login cause one renewal, and that only a refused renewal logs out, never a lost connection or a sleeping backend. On the phone you are still logged in after a restart.
- [x] **4. Log in, sign up, log out** (S, after 3). `/login`, `/signup`. Also `/forgot-password`, `/reset-password` and `/new-password`, one step per page: your email, the 6-digit code sent to it, a new password. The website has the same steps on `/forgot-password`. Version 0.2.0 of the app still asks for the code and the password together. The emails work since 26 December 2026; their settings in Supabase are described under "Password reset emails" in `Backend/RUNBOOK.md`.
  - From: `app/(auth)/`, `hooks/use-auth.ts`
  - Done when: an account made in the app works on the website and the other way round, and logging out clears the player.
- [x] **5. App frame** (M, after 4). Colours, fonts, messages, account menu and the bottom bar. The bar starts with Home, Search and Library. AI Playlist joins in phase 6.
  - From: `components/layout/`, `components/ui/`, `lib/constants/`, `DESIGN.md`, `tailwind.config.ts`
  - Done when: Back works as in other Android apps. Without an account you can open search, albums, artists, playlists, shared links and Listen Together. The rest asks you to log in.

## Phase 3: Player

- [x] **6. Queue rules** (M, after 2). Only the rules and their tests, without sound or a screen.
  - From: `stores/player-store.ts`
  - Done when each rule has a test: songs you queued play first and shuffle leaves them alone; repeat off, all and one; Previous restarts the song after 3 seconds; move, remove and clear; similar songs are added when fewer than 3 are left.
- [x] **7. Playback on those rules** (M, after 3 and 6). The next song is ready early, broken songs are skipped, the last session comes back, and plays are reported to the backend.
  - From: `stores/player-store.ts`, `lib/player/player-constants.ts`, `lib/api/user-signals.ts`
  - Done when: songs follow each other without a gap. Five broken songs in a row stop with a message. After the app is killed it comes back on the same song and second, paused. A song heard in the app shows once in Recently Played on the website.
- [x] **8. Mini player and full player** (M, after 5 and 7)
  - From: `components/player/`
  - Done when: the song, the position and play or pause always match the lock screen, a like shows on the website, and the mini player stays while you change screens.
- [x] **9. Queue panel** (M, after 8). Drag, select several, move to top, remove, clear.
  - From: `components/player/queue-panel.tsx`, `hooks/use-drag-reorder.ts`
  - Done when: changing the queue never interrupts the song that is playing.

## Phase 4: Find music

- [x] **10. Song row, cards and song menu** (M, after 8). The pieces every later screen is made of.
  - From: `components/music/`, `lib/image-loader.ts`
  - Done when: a tap plays, the playing song is marked, and a list of 500 songs scrolls smoothly.
- [x] **11. Search** (M, after 10). `/search`: songs, albums, artists, playlists, recent searches, and finding a song by a line of its lyrics.
  - From: `components/search/`, `hooks/use-search.ts`
  - Done when: results follow your typing, and a slow older answer never replaces a newer one.
- [x] **12. Album and artist** (M, after 10). `/albums/:id`, `/artists/:id`
  - From: `components/album/`, `components/artist/`
  - Done when: playing all songs, related artists and the About text work, and a follow shows on the website.
- [x] **13. Simple Home** (S, after 10). `/home` with Recents, biggest hits, trending and new releases.
  - From: `app/(app)/home/page.tsx`
  - Done when: a row that fails to load doesn't hide the others.
- [x] **14. Your liked songs and playlists, to play** (M, after 10). `/library/liked`, `/library/playlists`, `/playlists/:id`. Editing comes in phase 6.
  - From: the pages of the same name, `hooks/use-playlists.ts`
  - Done when: both match the website, and a playlist with several hundred songs opens and plays.

## Phase 5: Downloads

- [x] **15. Saved songs** (M, after 14). `/library/downloads`, "Download all" and "Save to this device".
  - From: `stores/offline-store.ts`, `hooks/use-download-track.tsx`
  - Done when: in flight mode a fresh start opens your saved songs at once and plays them, also after more than 7 days, when the login has run out. 50 songs finish after the app is closed. A full phone gives a clear message and keeps what is already saved.
  - Without internet the website used to show its login page after a minute. That is fixed there too since 25 December 2026 ([PR 93](https://github.com/Spyro007-06/musify/pull/93)).

## Stop: use it for a week

- [ ] Use it as your music app for a week, next to the current one. Note every time the music stops by itself, what you miss, and how much battery it takes.
- [ ] Decide: go on, fix first, or stop. Stopping costs nothing: delete the app, and the website and the current app are as they were.

## Phase 6: Library and playlists

- [x] **16. Library and Recently Played** (S, after 10). `/library`, `/library/recently-played`. Built early, with phase 4.
  - From: the pages of the same name
  - Done when: a song played on the website shows after pulling down to refresh.
- [x] **17. Create and change playlists** (M, after 14). Create, rename, delete, and add a song from any song menu.
  - From: `components/playlist/`
  - Done when: every change shows on the website, and a change that fails is undone on screen with a message.
- [x] **18. Edit a playlist** (M, after 17). Reorder, remove, add songs, share.
  - From: `app/(app)/playlists/[id]/page.tsx`
  - Done when: only the owner sees the edit buttons, a new order is still there after reopening, and a shared link also opens on a phone without the app.
- [x] **19. AI playlist and AI Studio** (M, after 17). `/ai/playlist`, `/ai`. The AI Playlist tab joins the bottom bar.
  - From: `components/ai/`, `hooks/use-ai.ts`
  - Done when: a request gives songs you can play and save, and reaching the hourly limit gives a clear message.

## Phase 7: Other screens and extras

- [x] **20. Full Home** (M, after 13). Mixes, artist stations, mood check-in, Discover Weekly, themed rows, genres and the language filter.
  - From: `app/(app)/home/page.tsx`, `components/home/`, `components/discover/`, `components/layout/language-selector.tsx`
  - Done when: the rows change with every start like on the website, and follow the mood and language you pick.
- [x] **21. Browse and Discover** (M, after 10). `/browse`, `/discover`
  - From: the pages of the same name, `hooks/use-recommendations.ts`
  - Done when: a genre card opens the songs of that genre, and every Discover row plays or opens.
- [ ] **22. Settings and profile** (M, after 5). `/settings`, `/profile`: account, name and photo, music preferences.
  - From: `components/user/`
  - Done when: every change shows on the website.
  - Still missing: the photo. The favourite artists and albums you typed on the website are kept, but only changed there.
- [x] **23. Quality, crossfade and sleep timer** (M, after 9 and 22). The crossfade button in the queue already works.
  - From: `components/user/playback-settings-info.tsx`, `components/player/queue-panel.tsx`
  - Done when: Auto drops to 160 kbps on 3G or with Data Saver on, and to 96 on 2G (this may need a little Kotlin). The sleep timer stops the music with the screen off.
- [x] **24. Lyrics** (M, after 8). In time with the song, in Latin script, and with the English meaning.
  - From: `components/player/lyrics-panel.tsx`
  - Done when: the lit line follows the singer, tapping a line jumps there, and scrolling by hand isn't fought.
- [ ] **25. DJ** (S, after 23)
  - From: `lib/player/dj.ts`
  - Done when: it speaks on every second song that starts by itself, also with the screen off, and the music always returns to full volume.
- [ ] **26. Stats** (S, after 16). `/library/stats` and its card to share, which the website already draws.
  - From: `app/(app)/library/stats/page.tsx`, `lib/utils/share-card.ts`
  - Done when: the numbers equal the website's for the same month, and the card opens in the share sheet.
  - Still missing: the card.

## Phase 8: Sharing and alerts

- [ ] **27. Links into the app** (M, after 10). `/share`: songs and playlists shared from Spotify, YouTube, YouTube Music, Apple Music, JioSaavn, Deezer or Gaana.
  - From: `app/(app)/share/page.tsx`
  - Done when: each opens the right screen with the app open, closed, and swiped away while playing.
- [ ] **28. Playlist import** (M, after 17 and 27). From a link, a pasted list or screenshots.
  - From: `components/playlist/create-playlist-modal.tsx`, `lib/playlist-import.ts`
  - Done when: long lists show progress, songs that weren't found are listed, and an import that broke off can be continued.
  - Built: the link. Still missing: the pasted list and the screenshots.
- [ ] **29. Listen Together** (M, after 27). `/together/:code`
  - From: `stores/together-store.ts`, `components/player/together-bar.tsx`
  - Done when: the app hosts while the website listens and the other way round, within 2 seconds of each other, also with the screen off. A friend without an account can join.
- [ ] **30. New-release alerts** (M, after 27). The only database change: the backend also remembers the app's push address and sends there.
  - From: `Backend/src/services/releaseAlerts.service.ts`, `lib/push.ts`
  - Done when: one release gives one alert per phone, also on a phone that had the website's alerts on. A tap opens the album. The website's alerts still pass their tests.

## Phase 9: Replace the current app

- [ ] **31. Build it as the current app** (M, after 1 to 30). Same app ID and signing key, higher version number, website links, share sheet, and the icon shortcuts Search, Liked Songs and Downloads.
  - From: `android/`
  - Done when: it installs over the current app on a real phone as an update, and a link from WhatsApp opens the right screen.
- [x] **32. Download link and update notice** (S). Built early for the beta: on Android phones the website offers `/musify-beta.apk`, which leads to the APK on GitHub Releases, and Home in the app says when a newer version is ready. In phase 9 `/musify.apk` has to lead there too.
  - From: `components/user/android-app-setting.tsx`, `app/(auth)/login/page.tsx`
  - Done when: an older version shows "Update available" and leads to the new APK.
- [ ] **33. Last check on two phones** (after 31). Yours, and one from a maker known for closing background apps, such as Xiaomi, Oppo or Vivo.
  - Done when: every screen has been compared with the website and nothing is missing. Then release.

After the release, keep `android/` for a month. Android won't install an older version over a newer one, so the way back is to rebuild the old app with a higher version number.

- [ ] **34. Wrapped** (M, after 26). `/library/wrapped`. Needed by December 2027, because its button only shows in December.
  - From: `app/(app)/library/wrapped/page.tsx`, `lib/wrapped/persona.ts`, `components/wrapped/`
  - Done when: the story plays with its soundtrack and each slide can be shared.
  - Built: the slides, which you tap or swipe through. Still missing: the soundtrack and sharing a slide.

## Swipes and the widget

Asked for on 26 December 2026. Everything a swipe does also has a button or a menu entry.

- Swipe a song row to the right to queue it, and a row of the queue to the left to remove it.
- Swipe the mini player or the big cover for the next or previous song, and the mini player up to open the player.
- Pull the player, the queue or Wrapped down to close it, and any list down to refresh it.
- Hold a song for its menu.
- The home-screen widget shows the song with Previous, Play and Next, as a row or, made higher, with the cover all over it. It needs Android 9.

## Choices (say so if you disagree)

- **Own app ID until phase 9:** `app.vercel.musify_adv.beta`, so it installs next to the current app. Then it takes over `app.vercel.musify_adv`.
- **Backend address:** `https://musify-adv.vercel.app/api`, through the website. If the backend moves, the app needs no new version.
- **Same screen addresses as the website** (`/albums/…`), so website links open the right screen.
- **Login lasts as long as on the website:** 7 days without use, then you log in again.
- **Android 8 or newer, as today.** Tablets get the phone layout.
- **Packages in use:** `just_audio`, `audio_service` and `audio_session` (playback), `flutter_secure_storage` (login), `flutter_riverpod` (answers from the backend), `go_router` (screens), `background_downloader` (downloads), `cached_network_image` (covers), `path_provider` (folders), `url_launcher` (opens the browser for an update), `lucide_icons_flutter` (the website's icons), `material_ui` (Flutter's own buttons and fields). Still to come: `app_links` (links), `realtime_client` (Listen Together), `firebase_messaging` (alerts), `flutter_tts` (DJ), `receive_sharing_intent` (songs shared into the app), `image_picker` (photos). None is discontinued, checked on 25 December 2026.

## Not rebuilt

- The start page for visitors (`/`), the song relay (`/saavn`), the service worker and the iPhone workarounds. Only the website needs them.
- The volume slider. The phone's buttons do that.
- Not planned: iPhone, a tablet layout, Android Auto.

## Changes outside `mobile/`

1. Phase 1: a CI check for `mobile/`, next to the two that exist.
2. Phase 8: alerts in the backend (task 30).
3. Done early: the backend's routes and a page on the website for a forgotten password (task 4), and the website's download link, its text and a small file with the newest version number (task 32).
4. Asked for together with the app's widget: a small player window on the website that stays on top of other windows (Chrome, Edge and Firefox on a computer).
5. A month after the release: `android/` is removed.
