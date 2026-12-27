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
import 'package:musify/screens/home.dart';
import 'package:musify/screens/search.dart';
import 'package:musify/screens/wrapped.dart';
import 'package:musify/widgets/basics.dart';
import 'package:musify/widgets/media.dart';

import 'downloads_test.dart' show FakeLoader;
import 'fake_backend.dart' show numbers, year;
import 'player_test.dart' show FakeEngine, FakeStore;

/// Answers from a list instead of the network.
class PageApi extends Api {
  PageApi() : super('', (read: () async => null, write: (_) async {}));

  final answers = <String, Object?>{};
  final waiting = <String, Completer<void>>{};
  final calls = <String>[];

  /// What came with the last request to a path.
  final sent = <String, Json?>{};
  String newest = version;
  bool offline = false;

  @override
  Future<String> newestVersion() async => newest;

  @override
  Future<dynamic> get(String path, [Map<String, String>? query]) async {
    calls.add(path);
    if (query != null) sent[path] = query;
    final page = path.startsWith('/music/mood/')
        ? '/music/mood'
        : query?['q'] == null
        ? path
        : '$path ${query!['q']}';
    await waiting[page]?.future;
    reached.value = !offline;
    if (offline) throw const ApiError(0, "Can't reach Musify. Check your internet connection.");
    if (query?['page'] != null && query!['page'] != '1') return const <Object>[];
    if (!answers.containsKey(page)) throw ApiError(500, 'No answer for $page');
    final answer = answers[page];
    return answer is ApiError ? throw answer : answer;
  }

  /// The answer to a change, when a test has one for it.
  Future<dynamic> _change(String call, [Json? body]) async {
    calls.add(call);
    if (body != null) sent[call.split(' ').last] = body;
    await waiting[call]?.future;
    final answer = answers[call];
    return answer is ApiError ? throw answer : answer;
  }

  @override
  Future<dynamic> post(String path, [Json? body]) async {
    final answer = await _change('POST $path', body);
    if (const ['/auth/login', '/auth/signup', '/auth/new-password'].contains(path)) {
      return {'user': listener, 'accessToken': 't'};
    }
    if (path == '/auth/verify-reset-code') {
      if (offline) throw const ApiError(0, "Can't reach Musify. Check your internet connection.");
      if (body!['code'] != '123456') throw const ApiError(400, 'That code is wrong or has expired.');
      return {'resetToken': 'from the right code'};
    }
    return answer;
  }

  @override
  Future<dynamic> put(String path, [Json? body]) => _change('PUT $path', body);
  @override
  Future<dynamic> delete(String path) => _change('DELETE $path');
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
  '/music/recommended': {'basis': 'history', 'tracks': songs},
  '/music/mood': [for (var i = 0; i < 4; i++) playlist('m$i', owner: 'JioSaavn')],
  '/music/categories': [
    for (final name in ['Tamil', 'Hip-Hop & Rap from the Coast', 'Kannada'])
      {'id': name.split(' ').first.toLowerCase(), 'name': name, 'gradient': 'from-[#4720ca] to-[#0b0b0f]'},
  ],
  '/music/albums': [
    for (var i = 0; i < 6; i++) {...album, 'id': 'al$i', 'artist': artist},
  ],
  for (final s in songs) '/music/tracks/${s['id']}': s,
  '/music/tracks/s0/lyrics': {
    'synced': true,
    'instrumental': false,
    'lines': [
      for (var i = 0; i < 30; i++) {'time': i * 10, 'text': i == 3 ? '' : 'Line $i \u0bb5\u0bb0\u0bbf'},
    ],
  },
  '/music/tracks/s0/lyrics/translation': {
    'lines': [
      for (var i = 0; i < 30; i++) {'latin': 'Vari $i', 'meaning': 'Row $i'},
    ],
  },
  '/recommendations': [
    {'id': 'a', 'title': 'Trending Tracks', 'subtitle': 'Popular on Musify today', 'type': 'tracks', 'items': songs},
    {'id': 'b', 'title': 'Moods', 'subtitle': 'For every hour', 'type': 'categories', 'items': <Object>[]},
  ],
  '/recommendations/discover': songs,
  '/recommendations/songs': songs,
  '/recommendations/albums': [album],
  '/recommendations/artists': [artist],
  '/ai/recommendations': [
    for (var i = 0; i < 12; i++) {'trackId': 's$i', 'score': .87, 'reason': 'You play a lot of film music'},
  ],
  '/user/mood': {'mood': null},
  '/user/preferences': {
    'favouriteLanguages': ['tamil'],
    'favouriteGenres': ['pop'],
    'favouriteArtists': ['a1'],
    'favouriteAlbums': <Object>[],
    'favouriteMoods': ['late night'],
  },
  '/user/stats': {
    ...numbers,
    'topTracks': [
      for (final s in songs.take(5)) {'track': s, 'plays': 12},
    ],
  },
  '/user/wrapped': {
    ...year,
    'topTracks': [
      for (final s in songs.take(5)) {'track': s, 'plays': 12},
    ],
  },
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

  /// A phone that shows a whole page at once.
  void tall(WidgetTester tester) {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(400, 3000);
    addTearDown(tester.view.reset);
  }

  /// Taps these words, or what a finder finds.
  Future<void> tap(WidgetTester tester, Object what) async {
    await tester.tap(what is Finder ? what : find.text('$what').hitTestable().last);
    await pass(tester, 1);
  }

  /// What the app asks Android itself for.
  List<MethodCall> listenToPhone(WidgetTester tester) {
    const phone = MethodChannel('musify/phone');
    final calls = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(phone, (call) async => calls.add(call));
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(phone, null));
    return calls;
  }

  /// The songs on the page, as they are listed.
  List<String> listed(WidgetTester tester) => [
    for (final row in tester.widgetList<SongRow>(find.byType(SongRow))) row.track.id,
  ];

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
      '/ai/playlist': 'AI Playlist Generator',
      '/settings': 'Audio & Playback',
      '/library/stats': 'Your month in music',
      '/discover': 'Discover Weekly',
      '/browse': 'Genres & Moods',
      '/browse?genre=hip-hop': 'Hip-Hop & Rap from the Coast',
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
          for (var i = 0; i < 60 && page.evaluate().isNotEmpty; i++) {
            await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
            if (tester.state<ScrollableState>(page.first).position.extentAfter == 0) break;
            await tester.drag(page.first, const Offset(0, -500), warnIfMissed: false);
            await tester.pump(const Duration(milliseconds: 500));
          }
          expect(tester.takeException(), isNull);
          speech.dispose();
          await finish(tester);
        });
      }
    }

    for (final (size, letters) in const [(Size(320, 568), 1.0), (Size(360, 740), 2.0)]) {
      testWidgets('lyrics and Wrapped at ${size.width.round()} wide, letters x$letters', (tester) async {
        tester.view
          ..devicePixelRatio = 1
          ..physicalSize = size;
        tester.platformDispatcher.textScaleFactorTestValue = letters;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearAllTestValues);
        await start(tester, path: '/library/stats');
        player.playFrom('Trending Now', Track(songs.first), Track.list(songs));
        open('/player');
        await pass(tester, 1);
        for (final button in ['Show lyrics', 'Latin script', 'Meaning', 'Original', 'Show artwork']) {
          await tester.ensureVisible(find.bySemanticsLabel(button));
          await tester.pump();
          await tester.tap(find.bySemanticsLabel(button));
          await pass(tester, 1);
        }
        router.pop();
        await pass(tester, 1);
        open('/library/wrapped');
        await pass(tester, 1);
        expect(find.text('YOUR YEAR IN MUSIC'), findsOneWidget);
        for (var i = 0; i < 9; i++) {
          await tester.tap(find.bySemanticsLabel('Next page'));
          await pass(tester, 1);
        }
        await tester.tap(find.text('Done'));
        await pass(tester, 1);
        expect((here(), tester.takeException()), ('/library/stats', null));
        await finish(tester);
      });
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

    testWidgets('logging out clears the player and the widget, and goes to the login page', (tester) async {
      await start(tester);
      final phone = listenToPhone(tester);
      player.playFrom('Trending Now', Track(songs.first), Track.list(songs));
      lastSearch = 'anirudh';
      await pass(tester, 1);
      await tester.tap(find.bySemanticsLabel('Account'));
      await pass(tester, 1);
      await tester.tap(find.text('Log out'));
      await pass(tester, 1);
      expect((here(), player.current, lastSearch), ('/login', null, ''));
      expect(phone.last.method, 'forgetSong');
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
      final page = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(find.text('Retry').first, 200, scrollable: page);
      await tester.drag(page, const Offset(0, -200)); // Out from under the mini player.
      await pass(tester, 1);
      await tester.tap(find.text('Retry').hitTestable().first);
      await pass(tester, 1);
      expect(here(), '/home');
      await finish(tester);
    });

    testWidgets('the app opens with what Home showed last, before the backend answers', (tester) async {
      tall(tester);
      await start(tester);
      await finish(tester);

      /// Starts the app again, with a backend that doesn't answer yet.
      Future<Completer<void>> again({required String who}) async {
        container = ProviderContainer(retry: (_, _) => null);
        final wakesUp = Completer<void>();
        backend = PageApi()
          ..answers.addAll({...catalogue, '/music/trending': <Object>[]})
          ..user = User({...listener, 'id': who});
        api = backend;
        for (final path in catalogue.keys) {
          backend.waiting[path] = wakesUp;
        }
        await start(tester, path: '/home', loggedIn: false);
        return wakesUp;
      }

      var wakesUp = await again(who: 'u1');
      expect(find.text('More of what you like'), findsOneWidget);
      expect(find.text('Recents'), findsOneWidget);
      await tester.tap(find.byType(SongCard).hitTestable().first);
      await pass(tester, 1);
      expect((player.playing, player.waiting, player.error), (true, false, null), reason: 'without the backend');
      wakesUp.complete();
      await pass(tester, 1);
      expect(container.read(remote(trendingSongs)).value, isEmpty, reason: 'the new answer took over');
      await finish(tester);

      wakesUp = await again(who: 'someone else');
      expect(find.text('Recents'), findsNothing, reason: 'not your songs');
      wakesUp.complete();
      await pass(tester, 1);
      await finish(tester);
    });

    testWidgets('logging out takes the last answers off the phone', (tester) async {
      await start(tester);
      expect(store.read('last-music-recently-played-page-1-limit-50')['answer'], isNotEmpty);
      await api.logout();
      await pass(tester, 1);
      expect(store.read('last-music-recently-played-page-1-limit-50'), isEmpty);
      await finish(tester);
    });

    testWidgets('once there is a connection, everything that failed loads by itself', (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(400, 12000);
      addTearDown(tester.view.reset);
      backend.offline = true;
      await start(tester);
      expect(find.textContaining('Unable to load').evaluate().length, greaterThan(10));
      backend.offline = false;
      await tester.tap(find.text('Retry').first);
      await pass(tester, 1);
      expect((find.textContaining('Unable to load').evaluate().length, find.text('Recents').evaluate().length), (0, 1));
      await finish(tester);
    });

    testWidgets('coming back to the app tries again too', (tester) async {
      tester.view.physicalSize = const Size(2400, 9000);
      addTearDown(tester.view.reset);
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

  testWidgets('albums and artists are shared as their page on the website', (tester) async {
    await start(tester, path: '/albums/al1');
    final phone = listenToPhone(tester);
    await tap(tester, find.bySemanticsLabel('Share album'));
    open('/artists/a1');
    await pass(tester, 1);
    await tap(tester, find.bySemanticsLabel('Share artist'));
    expect(
      [for (final call in phone) '${call.arguments}'.split('\n').last],
      ['$website/albums/al1', '$website/artists/a1'],
    );
    await finish(tester);
  });

  group('playlists of your own:', () {
    testWidgets('a new one, with the song that you added to it', (tester) async {
      backend.answers['POST /playlists'] = playlist('new');
      await start(tester, path: '/library/liked');
      await tester.longPress(find.textContaining('Song 0 '));
      await pass(tester, 1);
      await tap(tester, 'Add to playlist');
      await tap(tester, 'Create New Playlist');
      await tap(tester, 'Create Playlist');
      expect(find.text('Playlist title is required'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, ' Drive ');
      await tap(tester, 'Create Playlist');
      expect(backend.sent['/playlists'], {'title': 'Drive', 'description': '', 'isPublic': true});
      expect(backend.sent['/playlists/new/tracks'], {'trackId': 's0'});
      expect(find.textContaining('to Drive.'), findsOneWidget);
      await finish(tester);
    });

    testWidgets('other details, and gone after a question', (tester) async {
      await start(tester, path: '/playlists/p1');
      final options = find.bySemanticsLabel('Playlist options');
      await tap(tester, options);
      await tap(tester, 'Edit details');
      await tester.enterText(find.byType(TextField).first, 'Night drive');
      await tap(tester, find.byType(Switch));
      await tap(tester, 'Save');
      expect(backend.sent['/playlists/p1'], {
        'title': 'Night drive',
        'description': playlist('p1')['description'],
        'isPublic': false,
      });
      await tap(tester, options);
      await tap(tester, 'Delete');
      expect(backend.calls, isNot(contains('DELETE /playlists/p1')));
      await tap(tester, 'Delete Playlist');
      expect(backend.calls, contains('DELETE /playlists/p1'));
      expect(here(), '/library/playlists');
      await finish(tester);
    });

    testWidgets("someone else's can be shared, but not changed", (tester) async {
      backend.answers['/playlists/p2'] = playlist('p2', owner: 'someone');
      await start(tester, path: '/playlists/p2');
      expect(find.bySemanticsLabel('Playlist options'), findsNothing);
      final phone = listenToPhone(tester);
      await tap(tester, find.bySemanticsLabel('Share playlist'));
      expect(phone.single.arguments, endsWith('\n$website/playlists/p2'));
      await finish(tester);
    });

    testWidgets('a song goes at once, and an order that was refused goes back', (tester) async {
      await start(tester, path: '/playlists/p1');
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -400));
      await pass(tester, 1);
      backend.waiting['DELETE /playlists/p1/tracks/s0'] = Completer();
      await tester.longPress(find.textContaining('Song 0 '));
      await pass(tester, 1);
      await tap(tester, 'Remove from playlist');
      expect(listed(tester).first, 's1', reason: 'before the backend has answered');
      backend.answers['/playlists/p1'] = {...playlist('p1'), 'tracks': songs.sublist(1)};
      backend.waiting['DELETE /playlists/p1/tracks/s0']!.complete();
      await pass(tester, 1);
      expect(listed(tester).first, 's1');

      await tester.drag(find.byType(CustomScrollView), const Offset(0, 800));
      await pass(tester, 1);
      await tap(tester, find.bySemanticsLabel('Playlist options'));
      await tap(tester, 'Reorder');
      backend.answers['PUT /playlists/p1/tracks/order'] = const ApiError(500, 'no');
      await tap(tester, find.bySemanticsLabel(RegExp('^Move Song 2 .* up')));
      expect((backend.sent['/playlists/p1/tracks/order']!['trackIds'] as List).take(3), ['s2', 's1', 's3']);
      expect(find.text("Couldn't save the new order."), findsOneWidget);
      // Back leaves this mode, not the page.
      await tester.binding.handlePopRoute();
      await pass(tester, 1);
      expect((here(), listed(tester).first), ('/playlists/p1', 's1'));
      await finish(tester);
    });

    testWidgets('from a link to another app, which may not give every song', (tester) async {
      backend.answers['POST /playlists/import/link'] = {
        'playlist': playlist('p1'),
        'total': 100,
        'added': 99,
        'mayHaveMore': true,
        'unmatched': [
          {'title': 'Lost', 'artist': 'Someone'},
        ],
      };
      await start(tester, path: '/library/playlists');
      await tap(tester, 'Import a playlist');
      await tester.enterText(find.byType(TextField), 'spotify');
      await tap(tester, 'Import');
      expect(find.textContaining('Paste a link to a playlist'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'https://open.spotify.com/playlist/abc');
      await tap(tester, 'Import');
      expect(find.textContaining('Imported 99 of 100 songs'), findsOneWidget);
      expect(find.textContaining('the first 100 songs'), findsOneWidget);
      expect(find.text('Lost · Someone'), findsOneWidget);
      // The rest can follow into the same playlist.
      await tap(tester, 'Add the rest from screenshots');
      expect(find.textContaining('Import songs into “Playlist p1'), findsOneWidget);
      await tap(tester, 'Playlist link');
      await tap(tester, 'Import');
      expect(backend.sent['/playlists/import/link'], {
        'url': 'https://open.spotify.com/playlist/abc',
        'playlistId': 'p1',
      });
      await tap(tester, 'Open playlist');
      expect(here(), '/playlists/p1');
      await finish(tester);
    });

    testWidgets('from screenshots: a busy reader, a picture that won’t open, and songs that nobody has', (
      tester,
    ) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(400, 1200);
      addTearDown(tester.view.reset);
      const phone = MethodChannel('musify/phone');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        phone,
        (call) async => switch (call.method) {
          'pickPictures' => ['one', 'long', 'broken'],
          'slices' when call.arguments == 'broken' => throw PlatformException(code: 'picture'),
          'slices' => [for (var i = 0; i < (call.arguments == 'long' ? 5 : 1); i++) Uint8List(3)],
          _ => null,
        },
      );
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(phone, null));
      List<Json> read(int from, int to) => [
        for (var i = from; i < to; i++) {'title': 'Song $i', 'artist': 'Someone'},
      ];
      const reader = 'POST /playlists/import/screenshot', matcher = 'POST /playlists/p1/import/songs';
      backend.answers.addAll({
        reader: const ApiError(503, 'The screenshot reader is busy.'),
        'POST /playlists': playlist('p1'),
        matcher: {
          'added': 24,
          'unmatched': [
            {'title': 'Lost', 'artist': 'Someone'},
          ],
        },
      });
      await start(tester, path: '/library/playlists');
      await tap(tester, 'Import a playlist');
      await tap(tester, 'Screenshots');
      await tap(tester, 'Import');
      expect(find.text('Choose at least one screenshot.'), findsOneWidget);
      await tap(tester, 'Choose screenshots');
      await tap(tester, 'Add more screenshots'); // The same ones again: they count once.
      expect(find.text('3 screenshots chosen'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Old favourites');
      await tap(tester, 'Import');
      expect(find.textContaining('The reader is busy, trying again in'), findsOneWidget);
      backend.answers[reader] = {'songs': read(0, 30)};
      await pass(tester, 3);
      // The second read, of the two slices that are left, repeats some of the songs.
      await pass(tester, 2);
      expect(backend.calls.where((call) => call == reader), hasLength(3));
      expect((backend.sent['/playlists/import/screenshot']!['images'] as List), hasLength(2));
      expect(backend.sent['/playlists']!['title'], 'Old favourites');
      // Thirty songs, at most 25 at once.
      expect(backend.calls.where((call) => call == matcher), hasLength(2));
      expect(backend.sent['/playlists/p1/import/songs'], {'songs': read(25, 30)});
      expect(find.textContaining('Imported 28 of 30 songs into “Playlist p1'), findsOneWidget);
      expect(find.text('1 picture couldn’t be opened.'), findsOneWidget);
      expect(find.text('Lost · Someone'), findsNWidgets(2));

      // A reader that stays busy, and then a lost connection: what was read before is kept, and said.
      backend.answers[reader] = const ApiError(503, 'The screenshot reader is busy.');
      await tap(tester, 'Add the rest from screenshots');
      await tap(tester, 'Choose screenshots');
      await tap(tester, 'Import');
      await pass(tester, 115);
      expect(find.text('The screenshot reader is busy.'), findsOneWidget);
      backend.answers[reader] = {'songs': read(30, 32)};
      backend.answers[matcher] = const ApiError(0, 'No internet.');
      await tap(tester, 'Import');
      await pass(tester, 4);
      expect(find.text('2 songs couldn’t be added because the connection dropped.'), findsOneWidget);
      expect(backend.calls.where((call) => call == 'POST /playlists'), hasLength(1));
      await tap(tester, 'Open playlist');
      expect((here(), tester.takeException()), ('/playlists/p1', null));
      await finish(tester);
    });
  });

  group('gestures:', () {
    testWidgets('a song pulled to the right goes into the queue, but not from the edge: there Android goes back', (
      tester,
    ) async {
      tall(tester);
      tester.view.systemGestureInsets = const FakeViewPadding(left: 30, right: 30);
      await start(tester, path: '/library/liked');
      player.playFrom('Liked Songs', Track(songs.last), Track.list(songs));
      await pass(tester, 1);
      final row = tester.getRect(find.byType(SongRow).first);
      for (final (from, way) in [
        (Offset(20, row.center.dy), 300.0), // From the edge.
        (row.center, 60.0), // Not far enough.
        (row.center, -300.0), // The wrong way.
      ]) {
        await tester.dragFrom(from, Offset(way, 0));
        await pass(tester, 1);
        expect((player.queue.queued.length, player.current!.id), (0, 's19'));
      }
      await tester.dragFrom(row.center, const Offset(120, 0));
      await pass(tester, 1);
      expect(player.queue.queued.single.id, 's0');
      await finish(tester);
    });

    testWidgets('the player: sideways for another song, up to open it, down to close it', (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(400, 800);
      addTearDown(tester.view.reset);
      await start(tester, path: '/search');
      player.playFrom('Album', Track(songs.first), Track.list(songs));
      await pass(tester, 5);
      final mini = find.bySemanticsLabel(RegExp('^Open player'));
      await tester.drag(mini, const Offset(-200, 0));
      await pass(tester, 5);
      expect(player.current!.id, 's1');
      // Back to the song before, however long this one has been playing.
      await tester.drag(mini, const Offset(200, 0));
      await pass(tester, 1);
      expect(player.current!.id, 's0');
      await tester.fling(mini, const Offset(0, -60), 1000);
      await pass(tester, 1);
      expect(here(), '/player');

      final cover = find.byWidgetPredicate((widget) => widget is Cover && widget.size == 400).hitTestable();
      double at(int i) => tester.getTopLeft(find.byKey(ValueKey('s$i')).last).dx;
      final wide = at(1); // The next cover waits at the side.
      final finger = await tester.startGesture(tester.getCenter(cover));
      await finger.moveBy(const Offset(-50, 0));
      await finger.moveBy(const Offset(-150, 0));
      await tester.pump();
      final pulled = at(1);
      expect(pulled, lessThan(wide));
      expect(at(0), pulled - wide);
      await finger.up();
      await tester.pump();
      expect((player.current!.id, at(1)), ('s1', pulled), reason: 'it goes on from where the finger left it');
      await pass(tester, 1);
      expect((at(0), at(1)), (-wide, 0));
      // With a button the covers move the same way, and back.
      await tap(tester, find.bySemanticsLabel('Next track'));
      expect((player.current!.id, at(1), at(2)), ('s2', -wide, 0));
      unawaited(player.previous(restart: false));
      await pass(tester, 1);
      expect((player.current!.id, at(1), at(2)), ('s1', 0, wide));
      await tester.fling(cover, const Offset(0, 200), 1000);
      await pass(tester, 1);
      expect(here(), '/search');
      await finish(tester);
    });

    testWidgets('the queue: a song to the left is out, and the top pulled down closes it', (tester) async {
      await start(tester, path: '/search');
      player.playFrom('Album', Track(songs.first), Track.list(songs.take(6).toList()));
      open('/queue');
      await pass(tester, 1);
      await tester.drag(find.textContaining('Song 2 '), const Offset(-150, 0));
      await pass(tester, 1);
      expect([for (final track in player.queue.upcoming) track.id], ['s1', 's3', 's4', 's5']);
      await tester.fling(find.text('Queue'), const Offset(0, 200), 1000);
      await pass(tester, 1);
      expect(here(), '/search');
      await finish(tester);
    });
  });

  testWidgets('how you feel: a tap says it, another takes it back, and a failure changes nothing', (tester) async {
    await start(tester);
    bool chosen(String mood) => tester.widget<Choice>(find.widgetWithText(Choice, mood)).chosen;
    backend.answers['/user/mood'] = {'mood': 'party'};
    await tap(tester, 'Party');
    expect(backend.sent['/user/mood'], {'mood': 'party'});
    expect(chosen('Party'), true);
    backend.answers['POST /user/mood'] = const ApiError(500, 'no');
    await tap(tester, 'Focus');
    expect(find.text("Couldn't save your mood. Try again."), findsOneWidget);
    expect((chosen('Focus'), chosen('Party')), (false, true));
    backend.answers['/user/mood'] = {'mood': null};
    await tap(tester, 'Party');
    expect(backend.calls, contains('DELETE /user/mood'));
    expect(chosen('Party'), false);
    await finish(tester);
  });

  testWidgets('languages are saved without losing what else you like, and every list is asked for again', (
    tester,
  ) async {
    await start(tester, path: '/settings');
    await tap(tester, find.bySemanticsLabel('Languages'));
    await tap(tester, 'Telugu');
    backend.calls.clear();
    await tap(tester, 'Save');
    expect(backend.sent['/user/preferences'], {
      'favouriteLanguages': ['tamil', 'telugu'],
      'favouriteAlbums': <Object>[],
      'favouriteArtists': ['a1'],
      'favouriteGenres': ['pop'],
      'favouriteMoods': ['late night'],
    });
    expect(find.text('Now showing Tamil, Telugu only.'), findsOneWidget);
    expect(backend.calls, ['/user/preferences', 'POST /user/preferences', '/user/preferences']);
    await finish(tester);
  });

  testWidgets('settings: another name shows at once, and the sound quality is kept', (tester) async {
    tall(tester);
    await start(tester, path: '/settings');
    await tap(tester, '160 kbps');
    expect(player.quality, 160);
    await tester.enterText(find.byType(TextField), ' New Name ');
    await tap(tester, 'Save name');
    expect(backend.sent['/user/profile'], {'displayName': 'New Name'});
    expect((api.user!.displayName, api.user!.id, api.user!.email), ('New Name', 'u1', 'listener@example.com'));
    await finish(tester);
  });

  testWidgets('a playlist from a sentence, also when you have left the page meanwhile', (tester) async {
    const make = 'POST /ai/playlist/generate';
    tall(tester);
    await start(tester, path: '/ai/playlist');
    backend.answers[make] = {'playlistId': null, 'message': 'That says nothing about music.'};
    await tester.enterText(find.byType(TextField).first, 'qwerty');
    await tap(tester, 'Generate Playlist');
    expect(find.textContaining('That says nothing about music.'), findsOneWidget);

    backend.answers[make] = {'playlistId': 'p1', 'title': 'Night Drive', 'trackCount': 20};
    backend.waiting[make] = Completer();
    await tap(tester, 'Chill Hindi songs for late-night drives');
    await tap(tester, 'Generate Playlist');
    expect(backend.sent['/ai/playlist/generate'], {'prompt': 'Chill Hindi songs for late-night drives'});
    await tap(tester, 'Search');
    backend.waiting[make]!.complete();
    await pass(tester, 1);
    expect(find.text('"Night Drive" is ready.'), findsOneWidget);
    await tap(tester, 'Open');
    expect(here(), '/playlists/p1');
    await finish(tester);
  });

  testWidgets('your month in music, and the month before', (tester) async {
    final now = DateTime.now(), before = DateTime(now.year, now.month - 1);
    String name(DateTime month) => '${months[month.month - 1]} ${month.year}';
    tall(tester);
    await start(tester, path: '/library/stats');
    for (final words in [name(now), '5,284', '1 skip']) {
      expect(find.text(words), findsOneWidget);
    }
    backend.answers['/user/stats'] = {'plays': 0, 'skips': 0};
    await tap(tester, find.bySemanticsLabel('Previous month'));
    expect(backend.sent['/user/stats'], {
      'month': '${before.year}-${'${before.month}'.padLeft(2, '0')}',
      'tzOffset': '${now.timeZoneOffset.inMinutes}',
    });
    expect(find.text('Nothing played in ${name(before)}'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('lyrics follow the song, and a tap on a line goes there', (tester) async {
    await start(tester, path: '/search');
    player.playFrom('Album', Track(songs.first), Track.list(songs));
    open('/player');
    await pass(tester, 1);
    await tap(tester, find.bySemanticsLabel('Show lyrics'));
    String lit() => [
      for (final line in tester.widgetList<Tap>(find.byType(Tap)))
        if (line.selected ?? false)
          if (line.child case Padding(child: Column(children: [Text(:final data?, style: _), ...]))) data,
    ].join();
    expect(lit(), 'Line 0 \u0bb5\u0bb0\u0bbf');
    unawaited(player.seek(const Duration(seconds: 61)));
    await pass(tester, 1);
    expect(lit(), 'Line 6 \u0bb5\u0bb0\u0bbf');
    await tap(tester, 'Line 7 \u0bb5\u0bb0\u0bbf');
    expect(player.position.value.inSeconds, inInclusiveRange(70, 72));
    await tap(tester, 'Meaning');
    await pass(tester, 1); // The translation comes, and the line moves to the middle again.
    expect(find.text('Row 7').hitTestable(), findsOneWidget);
    await tap(tester, 'Latin script');
    expect(lit(), 'Vari 7');

    // Your own scrolling isn't undone right away.
    await tester.drag(find.text('Vari 7'), const Offset(0, 400));
    await pass(tester, 1);
    unawaited(player.seek(const Duration(seconds: 81)));
    await pass(tester, 1);
    expect(find.text('Vari 8').hitTestable(), findsNothing);
    // A tap on a line ends that.
    await tap(tester, 'Vari 2');
    unawaited(player.seek(const Duration(seconds: 91)));
    await pass(tester, 1);
    expect(find.text('Vari 9').hitTestable(), findsOneWidget);

    await tap(tester, 'Original');
    // On a phone everything below the words fits too, without scrolling.
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(360, 740);
    addTearDown(tester.view.reset);
    await pass(tester, 1);
    expect(tester.getBottomLeft(find.bySemanticsLabel('Queue')).dy, lessThanOrEqualTo(740));
    await tap(tester, find.bySemanticsLabel('Show artwork'));
    await finish(tester);
  });

  test('Wrapped: who you are as a listener, by the rules of the website', () {
    final year = catalogue['/user/wrapped']! as Json, me = persona(year);
    expect(me.title, 'The Golden-Hour Listener');
    expect(me.traits, [
      ('Repeat lover', '3.2 plays per song'),
      ('Tamil to the core', '98% of your songs'),
      ('Anirudh Ravichander loyalist', '23% of your plays'),
    ]);
    final spread = persona({
      ...year,
      'plays': 40,
      'uniqueTracks': 38,
      'topArtists': [
        {'name': 'A', 'plays': 3},
      ],
      'topLanguages': [
        for (final name in ['tamil', 'hindi', 'english']) {'name': name, 'plays': 13},
      ],
      'timeOfDay': {'morning': 0, 'afternoon': 0, 'evening': 0, 'night': 40},
    });
    expect(
      (spread.title, spread.traits.map((t) => t.$1).join(' ')),
      ('The Night Owl', 'Explorer Multilingual Artist hopper'),
    );
    // A year with nothing but plays still has something to say.
    expect(
      slidesOf({'plays': 5, 'uniqueTracks': 5, 'uniqueArtists': 2, 'minutesListened': 20}, 2026).map((s) => s.eyebrow),
      ['Your year in music', 'You listened for', 'You listened to', 'Your listening personality', 'Your 2026'],
    );
  });

  test('Home knows the artists and albums you play most', () {
    Track by(String id, List<String> artists, {String? album}) => Track({
      'id': id,
      'title': 'Song $id',
      'artwork': '$id.jpg',
      'artists': [
        for (final name in artists) {'id': name, 'name': name},
      ],
      'album': {'id': album ?? ''},
    });
    final tracks = [
      by('1', ['A'], album: 'x'),
      by('2', ['B', 'C'], album: 'y'),
      by('3', ['B', 'D']),
      by('4', ['unknown-artist'], album: 'x'),
    ];
    final [first, second] = favourites(tracks);
    expect((first.artist.name, first.songs, first.cover, second.artist.name), ('B', 2, '2.jpg', 'A'));
    expect(first.others, {'C', 'D'});
    expect(
      [for (final album in albumsOf(tracks)) (album.id, album.title, album.artwork)],
      [('x', 'Song 1', '1.jpg'), ('y', 'Song 2', '2.jpg')],
    );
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
      ..physicalSize = const Size(400, 12000);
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
