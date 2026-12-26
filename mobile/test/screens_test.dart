import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/api.dart';
import 'package:musify/app.dart';
import 'package:musify/downloads.dart';
import 'package:musify/main.dart';
import 'package:musify/models.dart';
import 'package:musify/player.dart';
import 'package:musify/router.dart';
import 'package:musify/screens/search.dart';
import 'package:musify/widgets/media.dart';

import 'downloads_test.dart' show FakeLoader;
import 'player_test.dart' show FakeEngine, FakeStore;

/// Answers from a list instead of the network.
class PageApi extends Api {
  PageApi() : super('', (read: () async => null, write: (_) async {}));

  final answers = <String, Object?>{};
  final waiting = <String, Completer<void>>{};
  final calls = <String>[];
  final sent = <String, Json?>{};
  String newest = version;
  bool offline = false;

  @override
  Future<String> newestVersion() async => newest;

  @override
  Future<dynamic> get(String path, [Map<String, String>? query]) async {
    calls.add(path);
    final page = query?['q'] == null ? path : '$path ${query!['q']}';
    await waiting[page]?.future;
    reached.value = !offline;
    if (offline) throw const ApiError(0, "Can't reach Musify. Check your internet connection.");
    if (query?['page'] != null && query!['page'] != '1') return const <Object>[];
    if (!answers.containsKey(page)) throw ApiError(500, 'No answer for $page');
    final answer = answers[page];
    return answer is ApiError ? throw answer : answer;
  }

  @override
  Future<dynamic> post(String path, [Json? body]) async {
    calls.add('POST $path');
    sent[path] = body;
    if (const ['/auth/login', '/auth/signup', '/auth/new-password'].contains(path)) {
      return {'user': listener, 'accessToken': 't'};
    }
    if (path == '/auth/verify-reset-code') {
      if (offline) throw const ApiError(0, "Can't reach Musify. Check your internet connection.");
      if (body!['code'] != '123456') throw const ApiError(400, 'That code is wrong or has expired.');
      return {'resetToken': 'from the right code'};
    }
  }

  @override
  Future<dynamic> delete(String path) async => calls.add('DELETE $path');
  @override
  void report(String method, String path, [Json? body]) {}
}

const listener = {
  'id': 'u1',
  'username': 'listener',
  'email': 'listener@example.com',
  'displayName': 'A Listener With A Long Name',
};

Json song(int n) => {
  'id': 's$n',
  'title': 'Song $n with a title that goes on for longer than any screen is wide',
  'duration': 215,
  'isExplicit': n.isOdd,
  'audioUrl': 'https://cdn.test/s${n}_320.mp4',
  'artists': [
    {'id': 'a1', 'name': 'Anirudh Ravichander'},
    {'id': 'a2', 'name': 'Ananthakrrishnan and the Orchestra'},
  ],
  'album': album,
};
const album = {'id': 'al1', 'title': 'Vikram (Original Motion Picture Soundtrack)', 'releaseYear': 2022};
const artist = {
  'id': 'a1',
  'name': 'Anirudh Ravichander',
  'isVerified': true,
  'followers': 12345678,
  'genres': ['Tamil', 'Telugu Film Soundtracks', 'Electronic', 'Pop'],
};
final songs = [for (var i = 0; i < 20; i++) song(i)];
Json playlist(String id, {String owner = 'listener'}) => {
  'id': id,
  'title': 'Playlist $id for a very long drive through the night',
  'description': 'Everything that goes well with an empty road and a full tank',
  'owner': owner,
  'isPublic': true,
  'tracks': songs,
};

final catalogue = <String, Object?>{
  '/music/trending': songs,
  '/music/new-releases': [
    for (var i = 0; i < 4; i++) {...album, 'id': 'al$i', 'artist': artist},
  ],
  '/music/top-hits': [for (var i = 0; i < 4; i++) playlist('h$i', owner: 'JioSaavn')],
  '/music/recently-played': songs,
  '/music/liked': [
    for (final s in songs) {...s, 'isLiked': true},
  ],
  '/music/autoplay': <Object>[],
  '/playlists': [playlist('p1'), for (var i = 0; i < 14; i++) playlist('movie-$i', owner: 'Movie Soundtrack')],
  '/playlists/p1': playlist('p1'),
  '/music/albums/al1': {...album, 'artist': artist, 'genre': 'Tamil', 'type': 'Soundtrack', 'tracks': songs},
  '/artists/a1': artist,
  '/artists/a1/top-tracks': songs,
  '/artists/a1/albums': [
    for (var i = 0; i < 4; i++) {...album, 'id': 'al$i'},
  ],
  '/artists/a1/related': [
    for (var i = 0; i < 4; i++) {...artist, 'id': 'r$i'},
  ],
  '/search vikram': {
    'tracks': songs,
    'albums': [
      {...album, 'artist': artist},
    ],
    'artists': [artist],
    'playlists': [playlist('p1')],
    'top': {'type': 'album', 'id': 'al1', 'title': album['title'], 'subtitle': 'Anirudh Ravichander'},
  },
};

const _forGuests = ['/login', '/signup', '/forgot-password', '/reset-password', '/new-password'];

/// Lets time go by. The app is never quite still, so waiting for that would take forever.
Future<void> pass(WidgetTester tester, num seconds) async {
  for (var i = 0; i < seconds * 4; i++) {
    await tester.pump(const Duration(milliseconds: 250));
  }
}

void main() {
  late PageApi backend;
  late FakeLoader loader;
  late Directory home;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    // The real letters: the stand-in of tests is twice as wide.
    for (final (family, file) in [('DM Sans', 'dm-sans'), ('Space Grotesk', 'space-grotesk')]) {
      await (FontLoader(family)..addFont(rootBundle.load('assets/fonts/$file-variable.ttf'))).load();
    }
  });

  setUp(() {
    home = Directory.systemTemp.createTempSync('musify-screens');
    Directory('${home.path}/songs').createSync();
    backend = PageApi()..answers.addAll(catalogue);
    api = backend;
    store = FakeStore();
    container = ProviderContainer(retry: (_, _) => null);
    likes = Likes();
    starting = true;
    lastSearch = '';
  });
  tearDown(() => home.deleteSync(recursive: true));

  /// Starts the app at [path], or where it starts by itself.
  Future<void> start(WidgetTester tester, {String? path, bool loggedIn = true, List<Json> saved = const []}) async {
    if (loggedIn) backend.user = User(listener);
    if (saved.isNotEmpty) {
      unawaited(store.write('downloads', {'songs': saved}));
      for (final s in saved) {
        File('${home.path}/songs/${s['id']}.m4a').writeAsStringSync('sound');
      }
    }
    loader = FakeLoader(home);
    downloads = Downloads(api, store, home, loader);
    player = Player(api, store, FakeEngine(), saved: downloads.audio, online: (_) async => true);
    router = makeRouter(start: path);
    wire();
    await tester.pumpWidget(const MusifyApp());
    await pass(tester, 1);
  }

  /// Ends what still runs, or the test complains.
  Future<void> finish(WidgetTester tester) async {
    unawaited(player.stop());
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await pass(tester, 10);
  }

  String here() => router.state.uri.toString();

  group('fits and speaks:', () {
    final screens = {
      '/home': 'Personalized For You',
      '/search': 'Recent searches',
      '/library': 'Your Library',
      '/library/liked': 'Liked Songs',
      '/library/playlists': 'Personal Playlists',
      '/library/recently-played': 'Listening History',
      '/library/downloads': 'Downloads',
      '/albums/al1': 'Anirudh Ravichander',
      '/artists/a1': 'Verified Artist',
      '/playlists/p1': 'Downloaded',
      '/login': 'Welcome back.',
      '/signup': 'Find your frequency.',
      '/forgot-password': 'Forgot your password?',
      '/reset-password': 'Check your email.',
      '/new-password': 'Choose a new password.',
      '/player': 'PLAYING FROM',
      '/queue': 'Now playing',
    };
    for (final MapEntry(key: path, value: words) in screens.entries) {
      for (final (size, letters) in const [(Size(320, 568), 1.0), (Size(360, 740), 2.0), (Size(411, 891), 1.0)]) {
        testWidgets('$path at ${size.width.round()} wide, letters x$letters', (tester) async {
          tester.view
            ..devicePixelRatio = 1
            ..physicalSize = size;
          tester.platformDispatcher.textScaleFactorTestValue = letters;
          addTearDown(tester.view.reset);
          addTearDown(tester.platformDispatcher.clearAllTestValues);
          final speech = tester.ensureSemantics();
          unawaited(
            store.write('searches', {
              'items': [
                {'type': 'song', 'id': 's1', 'title': 'Song', 'subtitle': 'Someone', 'track': song(1)},
              ],
            }),
          );
          backend.newest = '9.0.0'; // So the notice on Home has to fit too.
          // These two get the email from the page before.
          final needsEmail = path == '/reset-password' || path == '/new-password';
          await start(
            tester,
            path: needsEmail ? '/forgot-password' : path,
            saved: songs,
            loggedIn: !_forGuests.contains(path),
          );
          if (needsEmail) router.go(path, extra: 'a.listener.with.a.very.long.name@subdomain.of.a.long.example.com');
          player.playFrom('Trending Now', Track(songs.first), Track.list(songs));
          await pass(tester, 1);
          expect(find.textContaining(words), findsWidgets);

          // Every part of the page has to be built for a mistake to show.
          final page = find.byType(Scrollable).hitTestable();
          for (var i = 0; i < 12 && page.evaluate().isNotEmpty; i++) {
            await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
            await tester.drag(page.first, const Offset(0, -500), warnIfMissed: false);
            await tester.pump(const Duration(milliseconds: 500));
          }
          expect(tester.takeException(), isNull);
          speech.dispose();
          await finish(tester);
        });
      }
    }

    testWidgets('the menus', (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(320, 568);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await start(tester, path: '/library/liked');
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -500));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(LucideIcons.ellipsisVertical).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Download').last);
      await tester.pumpAndSettle();
      expect(find.text('Save to this device'), findsOneWidget);
      await finish(tester);
    });
  });

  group('finding your way:', () {
    testWidgets('Back closes what is on top, then goes to Home, then leaves', (tester) async {
      // Since Android 16 the app has to say beforehand whether it wants the next Back.
      var wanted = false;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'SystemNavigator.setFrameworkHandlesBack') wanted = call.arguments as bool;
        return null;
      });
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await start(tester);
      expect(here(), '/home');
      await tester.tap(find.text('Library'));
      await pass(tester, 1);
      await tester.tap(find.bySemanticsLabel('Liked Songs, 20 tracks'));
      await pass(tester, 1);
      player.playFrom('Liked Songs', Track(songs.first), Track.list(songs));
      await pass(tester, 1);
      await tester.tap(find.bySemanticsLabel(RegExp('^Open player')));
      await pass(tester, 1);
      expect(here(), '/player');
      final way = <String>[];
      while (wanted) {
        await tester.binding.handlePopRoute();
        await pass(tester, 1);
        way.add(here());
      }
      expect(way, ['/library/liked', '/library', '/home']);
      await finish(tester);
    });

    testWidgets('a guest can look around, and logs in for the rest', (tester) async {
      await start(tester, loggedIn: false);
      expect(here(), '/login?redirect=%2Fhome');
      await tester.tap(find.text('Continue without an account'));
      await pass(tester, 1);
      expect(here(), '/search');
      open('/albums/al1');
      await pass(tester, 1);
      expect(find.text('Play'), findsOneWidget);
      await tester.tap(find.text('Library'));
      await pass(tester, 1);
      expect(here(), '/login?redirect=%2Flibrary');

      await tester.enterText(find.byType(TextField).first, 'listener');
      await tester.enterText(find.byType(TextField).last, 'secret');
      await tester.tap(find.text('Log In'));
      await pass(tester, 1);
      expect(here(), '/library');
      await finish(tester);
    });

    testWidgets('a forgotten password: a code by email, a new password, and back to where you were', (tester) async {
      await start(tester, path: '/search', loggedIn: false);
      open('/albums/al1');
      await pass(tester, 1);
      Future<void> tap(String words) async {
        await tester.ensureVisible(find.text(words));
        await tester.tap(find.text(words));
        await pass(tester, 1);
      }

      Future<void> type(int field, String words) => tester.enterText(find.byType(TextField).at(field), words);
      String typed(int field) => tester.widget<TextField>(find.byType(TextField).at(field)).controller!.text;

      await tap('Log in');
      await type(0, 'listener@example.com');
      await tap('Forgot password?');
      expect((here(), typed(0)), ('/forgot-password', 'listener@example.com'));

      // Back leads to the login page, not out of the app.
      await tester.binding.handlePopRoute();
      await pass(tester, 1);
      expect((here(), typed(0)), ('/login', 'listener@example.com'));

      await tap('Forgot password?');
      await type(0, 'listener');
      await tap('I have a code');
      expect(find.text('Please enter a valid email address'), findsOneWidget);
      expect(here(), '/forgot-password');

      await type(0, 'listener@example.com');
      await tap('Send Code');
      expect(here(), '/reset-password');
      expect(backend.sent['/auth/forgot-password'], {'email': 'listener@example.com'});
      expect(find.textContaining('If listener@example.com has an account'), findsOneWidget);

      // Only the code, one box per digit.
      expect(find.byType(TextField), findsOneWidget);
      await type(0, '123');
      await tester.pump();
      expect([for (final digit in '123'.split('')) find.text(digit).evaluate().length], [1, 1, 1]);
      // A tap on any box goes on with the next empty one.
      await tester.tapAt(tester.getTopLeft(find.byType(TextField)) + const Offset(20, 20));
      final code = tester.widget<TextField>(find.byType(TextField)).controller!;
      expect(code.selection, const TextSelection.collapsed(offset: 3));
      await tap('Verify Code');
      expect(find.text('Please enter the 6-digit code from the email'), findsOneWidget);
      expect(backend.calls, isNot(contains('POST /auth/verify-reset-code')));

      // A code that was refused goes away, one that never arrived stays.
      await type(0, '000000');
      await tap('Verify Code');
      expect(find.text('That code is wrong or has expired.'), findsOneWidget);
      expect((here(), typed(0)), ('/reset-password', ''));
      backend.offline = true;
      await type(0, ' 123 4567');
      await tap('Verify Code');
      expect((here(), typed(0)), ('/reset-password', '123456'));
      backend.offline = false;

      // Back leads to the email, not out of the app.
      await tester.binding.handlePopRoute();
      await pass(tester, 1);
      expect((here(), typed(0)), ('/forgot-password', 'listener@example.com'));
      await tap('I have a code');
      await type(0, '123456');
      await tap('Verify Code');
      expect(backend.sent['/auth/verify-reset-code'], {'email': 'listener@example.com', 'code': '123456'});
      expect((here(), api.loggedIn), ('/new-password', false));

      // Only the new password.
      expect(find.byType(TextField), findsOneWidget);
      await type(0, 'new');
      await tap('Set New Password');
      expect(find.textContaining('Password needs 8+ characters'), findsOneWidget);
      expect(backend.calls, isNot(contains('POST /auth/new-password')));

      await type(0, 'N3w-password');
      await tap('Set New Password');
      expect(backend.sent['/auth/new-password'], {'resetToken': 'from the right code', 'password': 'N3w-password'});
      expect((here(), api.loggedIn), ('/albums/al1', true));
      await finish(tester);
    });

    testWidgets('Home offers a newer version of the app, once there is one', (tester) async {
      await start(tester);
      expect(find.text('Download'), findsNothing);
      await finish(tester);
      container = ProviderContainer(retry: (_, _) => null);
      backend.newest = '9.0.0';
      await start(tester);
      expect(find.text('A new version of Musify is ready.'), findsOneWidget);
      await finish(tester);
    });

    for (final (link, button, values) in [
      ('Log in', 'Log In', ['listener', 'secret']),
      ('Sign up', 'Create Account', ['listener@example.com', 'listener', '', 'Secret-12']),
    ]) {
      testWidgets('"$link" at the top leads back to the page you were on, now with your account', (tester) async {
        await start(tester, path: '/search', loggedIn: false);
        open('/albums/al1');
        await pass(tester, 1);
        await tester.tap(find.text(link));
        await pass(tester, 1);
        for (final (i, value) in values.indexed) {
          await tester.enterText(find.byType(TextField).at(i), value);
        }
        await tester.ensureVisible(find.text(button));
        await tester.tap(find.text(button));
        await pass(tester, 1);
        expect((here(), api.loggedIn), ('/albums/al1', true));
        expect(find.byType(TextField), findsNothing);
        expect(find.text(link), findsNothing);
        expect(find.bySemanticsLabel('Account'), findsOneWidget);
        await finish(tester);
      });
    }

    for (final (what, address, shown) in const [
      (
        'your photo',
        'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
        Image,
      ),
      ('your initials without a photo', null, Text),
      ('your initials when the photo is broken', 'data:image/png;base64,%', Text),
    ]) {
      testWidgets('the account button shows $what', (tester) async {
        backend.user = User({...listener, 'avatarUrl': address});
        await start(tester, path: '/library', loggedIn: false);
        final button = find.bySemanticsLabel('Account');
        for (final type in [Image, Text]) {
          final found = find.descendant(of: button, matching: find.byType(type));
          expect(found, type == shown ? findsOneWidget : findsNothing);
        }
        await finish(tester);
      });
    }

    testWidgets('when the login runs out, your own pages ask for it', (tester) async {
      await start(tester, path: '/library/liked');
      await api.logout();
      await pass(tester, 1);
      expect(here(), '/login?redirect=%2Flibrary%2Fliked');
      await finish(tester);
    });

    testWidgets('logging out clears the player and goes to the login page', (tester) async {
      await start(tester);
      player.playFrom('Trending Now', Track(songs.first), Track.list(songs));
      lastSearch = 'anirudh';
      await pass(tester, 1);
      await tester.tap(find.bySemanticsLabel('Account'));
      await pass(tester, 1);
      await tester.tap(find.text('Log out'));
      await pass(tester, 1);
      expect((here(), player.current, lastSearch), ('/login', null, ''));
      await finish(tester);
    });

    testWidgets('without a connection the app opens on the saved songs, and plays them', (tester) async {
      backend.offline = true;
      await start(tester, saved: songs);
      expect(here(), '/library/downloads');
      await tester.tap(find.textContaining('Song 3 '));
      await pass(tester, 1);
      expect((player.current!.id, player.playing, player.error), ('s3', true, null));

      // Home is still there to look at, and trying again doesn't lead away from it.
      await tester.tap(find.text('Home'));
      await pass(tester, 1);
      await tester.drag(find.text("Today's biggest hits"), const Offset(0, -200)); // Out from under the mini player.
      await pass(tester, 1);
      await tester.tap(find.text('Retry').first);
      await pass(tester, 1);
      expect(here(), '/home');
      await finish(tester);
    });

    testWidgets('once there is a connection, everything that failed loads by itself', (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(400, 3000);
      addTearDown(tester.view.reset);
      backend.offline = true;
      await start(tester);
      expect(find.textContaining('Unable to load'), findsNWidgets(3));
      backend.offline = false;
      await tester.tap(find.text('Retry').first);
      await pass(tester, 1);
      expect((find.textContaining('Unable to load').evaluate().length, find.text('Recents').evaluate().length), (0, 1));
      await finish(tester);
    });

    testWidgets('coming back to the app tries again too', (tester) async {
      backend.offline = true;
      await start(tester);
      backend.offline = false;
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await pass(tester, 1);
      expect(find.text('Recents'), findsOneWidget);
      await finish(tester);
    });

    testWidgets('a screen asks again for what failed on the one before', (tester) async {
      backend.answers.remove('/playlists');
      await start(tester);
      await pass(tester, 2);
      backend.answers['/playlists'] = catalogue['/playlists'];
      open('/library/playlists');
      await pass(tester, 1);
      expect(find.text('Personal Playlists'), findsOneWidget);

      // But only once: what keeps failing isn't asked for in circles.
      backend.answers.remove('/playlists/p1');
      open('/playlists/p1');
      await pass(tester, 30);
      expect(backend.calls.where((c) => c == '/playlists/p1').length, 1);
      await finish(tester);
    });

    testWidgets('saved songs open even when the login has run out', (tester) async {
      backend.offline = true;
      await start(tester, saved: songs, loggedIn: false);
      expect(here(), '/library/downloads');
      await finish(tester);
    });
  });

  group('search:', () {
    Json found(String title) => {
      'tracks': [
        {...song(1), 'id': title, 'title': title},
      ],
      'albums': <Json>[],
      'artists': <Json>[],
      'playlists': <Json>[],
    };

    testWidgets('follows the typing, and older answers never replace newer ones', (tester) async {
      backend.answers.addAll({'/search a': found('Old'), '/search ab': found('New')});
      backend.waiting.addAll({'/search a': Completer(), '/search ab': Completer()});
      await start(tester, path: '/search');
      await tester.enterText(find.byType(TextField), 'a');
      await pass(tester, .5);
      await tester.enterText(find.byType(TextField), 'ab');
      await pass(tester, .5);
      backend.waiting['/search ab']!.complete();
      await pass(tester, .5);
      expect(find.text('New'), findsOneWidget);
      backend.waiting['/search a']!.complete();
      await pass(tester, .5);
      expect((find.text('New').evaluate().length, find.text('Old').evaluate().length), (1, 0));

      // Fast typing asks once.
      backend.calls.clear();
      for (final typed in ['v', 'vi', 'vik', 'vikram']) {
        await tester.enterText(find.byType(TextField), typed);
        await tester.pump(const Duration(milliseconds: 100));
      }
      await pass(tester, 1);
      expect(backend.calls.where((c) => c == '/search'), hasLength(1));
      expect(find.text('Top result'), findsOneWidget);
      await finish(tester);
    });

    testWidgets('a song you pick plays by itself and is remembered', (tester) async {
      backend.answers['/search one'] = found('One');
      await start(tester, path: '/search');
      await tester.enterText(find.byType(TextField), 'one');
      await pass(tester, 1);
      await tester.tap(find.text('One'));
      await pass(tester, 1);
      expect((player.current!.id, player.queue.tracks.length, player.queue.source), ('One', 1, '"one" in Search'));
      await tester.tap(find.bySemanticsLabel('Clear search input'));
      await pass(tester, 1);
      expect(find.text('Song • Anirudh Ravichander, Ananthakrrishnan and the Orchestra'), findsOneWidget);
      await finish(tester);
    });

    testWidgets('finds songs by a line of their lyrics, but only when asked', (tester) async {
      const line = 'naa ready dhaan varava';
      backend.answers['/search $line'] = catalogue['/search vikram'];
      backend.answers['/music/lyrics-search $line'] = const ApiError(503, 'busy');
      await start(tester, path: '/search');
      await tester.enterText(find.byType(TextField), line);
      await pass(tester, 2);
      expect(backend.calls, isNot(contains('/music/lyrics-search')));
      await tester.tap(find.text('Find songs with these lyrics'));
      await pass(tester, 1);
      expect(find.text('The lyrics helper is busy. Try again in a minute.'), findsOneWidget);
      backend.answers['/music/lyrics-search $line'] = [song(1), song(2)];
      await tester.tap(find.text('Try again'));
      await pass(tester, 1);
      expect(find.descendant(of: find.byType(LyricSearch), matching: find.byType(SongRow)), findsNWidgets(2));
      await finish(tester);
    });

    test('keeps the last twelve searches, each once', () {
      var recents = <Recent>[];
      for (var i = 0; i < 14; i++) {
        recents = addRecent(recents, {'type': 'song', 'id': 's$i'});
      }
      recents = addRecent(recents, {'type': 'song', 'id': 's5'});
      recents = addRecent(recents, {'type': 'album', 'id': 's5'});
      expect([for (final r in recents) '${r['type']} ${r['id']}'].take(3), ['album s5', 'song s5', 'song s13']);
      expect(recents, hasLength(12));
    });
  });

  testWidgets('of 500 songs only what shows is built', (tester) async {
    backend.answers['/music/liked'] = [for (var i = 0; i < 500; i++) song(i)];
    await start(tester, path: '/library/liked');
    expect(find.text('500 songs'), findsOneWidget);
    expect(find.byType(SongRow).evaluate().length, inInclusiveRange(1, 25));
    await finish(tester);
  });

  testWidgets('a like shows everywhere at once', (tester) async {
    backend.answers['/music/liked'] = <Object>[];
    await start(tester, path: '/library');
    expect(find.text('0 tracks'), findsOneWidget);
    player.playFrom('Trending Now', Track(songs.first), Track.list(songs));
    await pass(tester, 1);
    await tester.tap(find.bySemanticsLabel('Like').last); // In the mini player.
    await pass(tester, 1);
    expect(backend.calls, contains('POST /music/tracks/s0/like'));
    expect(find.text('1 track'), findsOneWidget);
    expect(player.current!.isLiked, isTrue);
    await finish(tester);
  });

  testWidgets('several songs of the queue move up or go at once, and the playing one plays on', (tester) async {
    await start(tester, path: '/queue');
    player.playFrom('Trending Now', Track(songs.first), Track.list(songs.take(6).toList()));
    await pass(tester, 1);
    await tester.tap(find.text('Edit'));
    await pass(tester, 1);
    String order() => [...player.queue.queued, ...player.queue.upcoming].map((t) => t.id).join(' ');
    for (final n in [3, 5]) {
      await tester.tap(find.textContaining('Song $n '));
    }
    await tester.pump();
    await tester.tap(find.text('Move up'));
    await pass(tester, 1);
    expect(order(), 's3 s5 s1 s2 s4');
    await tester.tap(find.textContaining('Song 1 '));
    await tester.pump();
    await tester.tap(find.text('Remove'));
    await pass(tester, 1);
    expect(order(), 's3 s5 s2 s4');
    expect((player.current!.id, player.playing), ('s0', true));
    await finish(tester);
  });

  testWidgets('a part that fails leaves the rest of Home', (tester) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(400, 3000);
    addTearDown(tester.view.reset);
    backend.answers.remove('/music/top-hits');
    await start(tester);
    expect((find.text('Recents').evaluate().length, find.text('New Releases').evaluate().length), (1, 1));
    expect(find.text("Today's biggest hits"), findsOneWidget);
    expect(find.text("Unable to load today's biggest hits"), findsOneWidget);
    backend.answers['/music/top-hits'] = catalogue['/music/top-hits'];
    await tester.tap(find.text('Retry'));
    await pass(tester, 1);
    expect(find.text("Unable to load today's biggest hits"), findsNothing);
    await finish(tester);
  });
}
