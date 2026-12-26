import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:musify/api.dart';
import 'package:musify/models.dart';
import 'package:musify/store.dart';

import 'fake_backend.dart' show FakeBackend;

void main() {
  late FakeBackend backend;
  late String? saved;

  Api open({List<int> waits = const [0, 0, 0]}) =>
      Api(backend.address, (read: () async => saved, write: (v) async => saved = v), wakeUpWaits: waits);

  Future<Api> loggedIn() async {
    final api = open();
    await api.login(' listener ', FakeBackend.password);
    return api;
  }

  setUp(() async {
    saved = null;
    backend = FakeBackend();
    await backend.start();
  });
  tearDown(() => backend.stop());

  test('login: by username or email, and a wrong password shows the backend\'s words', () async {
    final api = await loggedIn();
    expect(api.user?.username, 'listener');
    await api.logout();
    await api.login('listener@example.com', FakeBackend.password);
    expect(api.loggedIn, true);
    await expectLater(
      open().login('listener', 'wrong'),
      throwsA(isA<ApiError>().having((e) => e.message, 'message', 'Invalid email or password.')),
    );
  });

  test('sign-up logs in, unless the account needs confirming first', () async {
    final api = open();
    expect(await api.signUp(email: 'a@b.co', username: 'confirm', password: 'x'), false);
    expect(api.loggedIn, false);
    expect(await api.signUp(email: 'a@b.co', username: 'new', password: 'x'), true);
    expect(api.loggedIn, true);
  });

  test('only the emailed code lets you set a new password, and that logs you in', () async {
    final api = open();
    await api.sendCode('listener@example.com');
    await expectLater(
      api.checkCode('listener@example.com', '000000'),
      throwsA(isA<ApiError>().having((e) => e.message, 'message', 'That code is wrong or has expired.')),
    );
    await expectLater(api.setPassword('N3w-password'), throwsA(isA<ApiError>()));

    await api.checkCode('listener@example.com', FakeBackend.code);
    expect((api.loggedIn, saved), (false, null));
    await api.setPassword('N3w-password');
    expect((api.user?.username, saved != null), ('listener', true));
    await expectLater(open().login('listener', FakeBackend.password), throwsA(isA<ApiError>()));
    await open().login('listener', 'N3w-password');
  });

  test('knows its own version and asks the website for the newest', () async {
    expect(File('pubspec.yaml').readAsStringSync(), contains('\nversion: $version+'));
    backend.newest = '9.0.0';
    expect(await open().newestVersion(), '9.0.0');
  });

  test('ten requests with an expired login cause one renewal', () async {
    final api = await loggedIn();
    backend.access.clear();
    await Future.wait([for (var i = 0; i < 10; i++) api.get('/auth/me')]);
    expect(backend.count('POST /auth/refresh'), 1);

    // The same when the app knows by itself that the login has run out.
    backend.lasts = 0;
    await api.logout();
    await api.login('listener', FakeBackend.password);
    backend.lasts = 3600;
    await Future.wait([for (var i = 0; i < 10; i++) api.get('/auth/me')]);
    expect(backend.count('POST /auth/refresh'), 2);
  });

  test('still logged in after a restart, also with an expired login', () async {
    await loggedIn();
    backend.access.clear();
    final api = open();
    await api.restore();
    expect(api.user?.displayName, 'Test Listener');
    await api.get('/auth/me');
    final again = open();
    await again.restore();
    await again.get('/auth/me');
    expect(backend.count('POST /auth/refresh'), 1, reason: 'the renewed login was saved');
  });

  test('a refused renewal logs out', () async {
    final api = await loggedIn();
    var told = 0;
    api.addListener(() => told++);
    backend.access.clear();
    backend.refresh.clear();
    await expectLater(api.get('/auth/me'), throwsA(isA<ApiError>().having((e) => e.status, 'status', 401)));
    expect((api.loggedIn, saved, told), (false, null, 1));
  });

  test('a lost connection, a sleeping backend or a limit never log out', () async {
    final api = await loggedIn();
    backend.access.clear();

    final port = backend.port;
    await backend.stop();
    await expectLater(api.get('/auth/me'), throwsA(isA<ApiError>().having((e) => e.status, 'status', 0)));
    expect((api.loggedIn, api.reached.value), (true, false));

    await backend.start(port);
    backend.down = 50;
    await expectLater(api.get('/auth/me'), throwsA(isA<ApiError>().having((e) => e.status, 'status', 502)));
    expect((api.loggedIn, api.reached.value), (true, false));

    backend.down = 0;
    backend.limited = 1;
    await expectLater(api.get('/auth/me'), throwsA(isA<ApiError>()));
    expect((api.loggedIn, api.reached.value), (true, true));

    await api.get('/auth/me');
  });

  test('waits for a sleeping backend', () async {
    final api = await loggedIn();
    backend.down = 3;
    await api.get('/auth/me');
    backend.down = 2;
    await api.post('/music/tracks/1/like');
    expect(backend.liked.single['id'], '1');
  });

  test('when Musify itself can\'t right now, it\'s asked once more, not for a minute', () async {
    backend.away = 50;
    await expectLater(
      open().get('/music/tracks/1'),
      throwsA(isA<ApiError>().having((e) => e.message, 'message', startsWith('Music catalog'))),
    );
    expect(backend.count('GET /music/tracks/1'), 2);
  });

  test('the notice after four seconds is about a sleeping backend, not about any slow answer', () async {
    final awake = await loggedIn(), hold = Completer<void>();
    backend
      ..access.clear()
      ..slowRenewal = hold.future;
    final held = awake.get('/auth/me');
    await Future<void>.delayed(const Duration(milliseconds: 300));

    backend.down = 1;
    final asleep = open(waits: const [5]), waiting = asleep.get('/auth/csrf');
    await Future<void>.delayed(const Duration(milliseconds: 4300));
    expect((awake.slow.value, asleep.slow.value), (false, true));

    hold.complete();
    await Future.wait([held, waiting]);
    expect(asleep.slow.value, false);
  });

  test('a handshake that no longer counts is made again', () async {
    final api = await loggedIn();
    await api.post('/music/tracks/1/like');
    backend.forgetHandshakes();
    await api.post('/music/tracks/2/like');
    expect(backend.liked.length, 2);
  });

  test('a public Wi-Fi\'s login page is an error, not an empty answer, and doesn\'t log out', () async {
    final api = await loggedIn();
    backend.access.clear();
    backend.portal = true;
    await expectLater(api.get('/music/liked'), throwsA(isA<ApiError>().having((e) => e.status, 'status', 0)));
    expect(api.loggedIn, true);
  });

  test('a renewal that ends after logging out doesn\'t log in again', () async {
    final api = await loggedIn();
    backend.access.clear();
    final slow = Completer<void>();
    backend.slowRenewal = slow.future;
    final late = api.get('/auth/me').then((_) {}, onError: (_) {});
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final logout = api.logout();
    await logout;
    expect(api.loggedIn, false);
    slow.complete();
    await late;
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect((api.loggedIn, saved), (false, null));
  });

  test('guests report nothing', () async {
    open().report('POST', '/user/history', {'trackId': '1'});
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(backend.calls, isEmpty);
  });

  test('a field of the wrong kind counts as missing', () {
    final track = Track({
      'id': 7,
      'title': 5,
      'artwork': {'url': 'x'},
      'duration': '3:07',
      'album': 'Vikram',
      'artists': 'Anirudh',
    });
    expect(
      (track.id, track.title, track.artwork, track.duration, track.album, track.artistNames),
      ('7', '', null, Duration.zero, null, 'Unknown Artist'),
    );
    final playlist = Playlist({
      'id': 'p',
      'owner': {'username': 'x'},
      'tracksCount': '12',
      'tracks': [
        null,
        3,
        {'id': 1},
      ],
    });
    expect((playlist.owner, playlist.tracksCount, playlist.tracks.length), (null, null, 1));
  });

  test('saved files survive a broken one and overlapping writes', () async {
    final dir = await Directory.systemTemp.createTemp('musify');
    addTearDown(() => dir.delete(recursive: true));
    final store = Store(dir);
    expect(store.read('player'), isEmpty);
    await Future.wait([
      for (var i = 0; i < 20; i++) store.write('player', {'at': i}),
    ]);
    expect(store.read('player'), {'at': 19});
    File('${dir.path}/player.json').writeAsStringSync('{"at": 1');
    expect(store.read('player'), isEmpty);
  });
}
