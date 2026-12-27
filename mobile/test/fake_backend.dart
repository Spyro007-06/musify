import 'dart:async';
import 'dart:convert';
import 'dart:io';

typedef Json = Map<String, dynamic>;

/// Stands in for the backend, in tests and to try the app without a real account:
///
///     dart run test/fake_backend.dart
///     flutter run --dart-define=API=http://10.0.2.2:8787/api
///
/// Accounts, likes, playlists and history live in its memory, and what an AI would say is made up. Search, albums,
/// artists and lyrics come from the real site.
Future<void> main() async {
  final backend = FakeBackend(live: 'https://musify-adv.vercel.app');
  await backend.start(8787);
  stdout.writeln('Fake backend on http://127.0.0.1:8787/api. Log in as "listener" with "${FakeBackend.password}".');
  // Settings for a test run: POST /fake?down=3, ?expired=1, ?refused=1, ?broken=5, ?portal=1, ?newest=9.0.0
}

/// A listener's month, as in the self-check of frontend/lib/wrapped/persona.ts.
const numbers = {
  'minutesListened': 5284,
  'plays': 1774,
  'skips': 1,
  'uniqueTracks': 558,
  'uniqueArtists': 426,
  'topArtists': [
    {'id': 'a1', 'name': 'Anirudh Ravichander', 'plays': 407},
    {'id': 'a2', 'name': 'Ananthakrrishnan and the Orchestra', 'plays': 31},
  ],
  'topLanguages': [
    {'name': 'tamil', 'plays': 1732},
    {'name': 'english', 'plays': 21},
  ],
};

/// And a year.
final year = {
  ...numbers,
  'firstListen': '${DateTime.now().year}-03-09',
  'newArtists': null,
  'months': [
    for (var i = 1; i <= 12; i++) {'month': '2026-${'$i'.padLeft(2, '0')}', 'minutes': i * 1000, 'plays': i * 10},
  ],
  'peakMonth': '2026-12',
  'longestStreak': {'days': 12, 'start': '2026-06-03', 'end': '2026-06-14'},
  'timeOfDay': {'morning': 407, 'afternoon': 525, 'evening': 608, 'night': 234},
};

class FakeBackend {
  FakeBackend({this.live});

  static const password = 'Passw0rd!';

  /// What the email would say.
  static const code = '123456';
  static const user = {
    'id': 'u1',
    'email': 'listener@example.com',
    'username': 'listener',
    'displayName': 'Test Listener',
  };

  /// Where public requests go. Null in tests: they never leave the computer.
  final String? live;

  final calls = <String>[];
  int count(String call) => calls.where((c) => c == call).length;

  /// Answers this many requests as if it were asleep.
  int down = 0;

  /// Answers this many requests with "not right now", as when the music catalogue is away.
  int away = 0;

  /// Answers this many renewals with "too many requests".
  int limited = 0;

  /// Answers with a web page, as a public Wi-Fi does before you log in to it.
  bool portal = false;

  /// This many songs of each list can't be played.
  int broken = 0;

  /// The version that the website offers.
  String? newest;

  /// What logs you in now, after a reset.
  String _password = password;

  /// What the right code gave. It works once.
  String? _resetToken;

  /// Seconds a login lasts.
  int lasts = 3600;

  /// Holds renewals back until this completes.
  Future<void>? slowRenewal;

  final access = <String>{};
  final refresh = <String>{};
  final _csrf = <String, String?>{};
  int _made = DateTime.now().millisecondsSinceEpoch; // So a login's names differ after a restart, like real ones.

  final liked = <Json>[];
  final history = <Json>[];
  final reports = <Json>[];
  final playlists = <Json>[];
  final following = <String>{};
  final _me = <String, Object?>{...user};
  Object? _mood;
  bool _busy = true;
  Json _taste = {
    'favouriteLanguages': ['tamil'],
    'favouriteArtists': ['Anirudh Ravichander'],
  };

  HttpServer? _server;
  int get port => _server!.port;
  String get address => 'http://127.0.0.1:$port/api';

  Future<void> start([int port = 0]) async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
    _server!.listen(
      (request) => _answer(request).catchError((Object e) async {
        request.response.statusCode = 500;
        await _json(request.response, {'success': false, 'message': 'Fake backend: $e'});
      }),
    );
  }

  Future<void> stop() async => _server?.close(force: true);

  /// A new secret, as after a restart: old handshakes don't count any more.
  void forgetHandshakes() => _csrf.clear();

  Future<void> _json(HttpResponse response, Object body) {
    response.headers.contentType = ContentType.json;
    response.write(jsonEncode(body));
    return response.close();
  }

  Future<void> _answer(HttpRequest request) async {
    final response = request.response;
    final path = request.uri.path.replaceFirst('/api', '');
    final call = '${request.method} $path';
    final body = await utf8.decodeStream(request);

    if (path == '/fake') {
      final set = request.uri.queryParameters;
      down = int.parse(set['down'] ?? '$down');
      limited = int.parse(set['limited'] ?? '$limited');
      broken = int.parse(set['broken'] ?? '$broken');
      newest = set['newest'] ?? newest;
      if (set['portal'] != null) portal = set['portal'] == '1';
      if (set['expired'] == '1') access.clear();
      if (set['refused'] == '1') refresh.clear();
      return _json(response, {'calls': calls, 'liked': liked, 'history': history, 'reports': reports});
    }

    if (path == '/musify-beta.json') return _json(response, {'version': newest});

    calls.add(call);
    if (portal) {
      response.headers.contentType = ContentType.html;
      response.write('<html>Log in to this Wi-Fi</html>');
      return response.close();
    }
    if (down > 0) {
      down--;
      response.statusCode = 502;
      response.write('asleep');
      return response.close();
    }

    Future<void> ok(Object? data) => _json(response, {'success': true, 'message': 'OK', 'data': data});
    Future<void> no(int status, String message) {
      response.statusCode = status;
      return _json(response, {'success': false, 'message': message});
    }

    if (away > 0) {
      away--;
      return no(503, 'Music catalog is temporarily unavailable. Please try again shortly.');
    }

    final cookies = {for (final c in request.cookies) c.name: c.value};
    final key = cookies['refreshToken'];

    if (call == 'GET /auth/csrf') {
      final token = 'csrf-${++_made}';
      _csrf[token] = key;
      response.headers.add('set-cookie', 'x-csrf-token=$token; Path=/; HttpOnly; Secure; SameSite=Strict');
      return _json(response, {'csrfToken': token});
    }
    if (request.method != 'GET') {
      final token = request.headers.value('x-csrf-token');
      if (token == null || token != cookies['x-csrf-token'] || !_csrf.containsKey(token) || _csrf[token] != key) {
        return no(403, 'Invalid or missing CSRF token.');
      }
    }

    Json session() {
      final n = ++_made;
      access.add('access-$n');
      refresh.add('refresh-$n');
      response.headers.add(
        'set-cookie',
        'refreshToken=refresh-$n; Max-Age=604800; Path=/; HttpOnly; Secure; SameSite=Strict',
      );
      return {'user': _me, 'accessToken': 'access-$n', 'expiresIn': lasts};
    }

    final json = body.isEmpty ? <String, dynamic>{} : jsonDecode(body) as Json;
    switch (call) {
      case 'POST /auth/login':
        final who = json['email'] ?? json['username'];
        if (json['password'] != _password || (who != user['email'] && who != user['username'])) {
          return no(401, 'Invalid email or password.');
        }
        return ok(session());
      case 'POST /auth/signup':
        if (json['username'] == 'taken') return no(409, 'Username is already taken.');
        if (json['username'] == 'confirm') return ok({'user': user});
        return ok(session());
      case 'POST /auth/forgot-password':
        return ok(null);
      case 'POST /auth/verify-reset-code':
        if (json['email'] != user['email'] || json['code'] != code) {
          return no(400, 'That code is wrong or has expired.');
        }
        return ok({'resetToken': _resetToken = 'reset-${++_made}'});
      case 'POST /auth/new-password':
        if (_resetToken == null || json['resetToken'] != _resetToken) {
          return no(400, 'That took too long. Please ask for a new code.');
        }
        _resetToken = null;
        _password = json['password'] as String;
        return ok(session());
      case 'POST /auth/refresh':
        await slowRenewal;
        if (limited > 0) {
          limited--;
          return no(429, 'Too many requests, please try again in 5 minutes.');
        }
        if (key == null) return no(400, 'Refresh token is required');
        if (!refresh.remove(key)) return no(401, 'Refresh token is invalid or expired.');
        return ok(session());
    }

    final token = request.headers.value('authorization')?.replaceFirst('Bearer ', '');
    final loggedIn = access.contains(token);
    if (token != null && !loggedIn) return no(401, 'Token is invalid or expired.');

    final song = RegExp(r'^/music/tracks/([^/]+)/(like|stream|download)$').firstMatch(path);
    if (song != null && song[2] == 'stream' && loggedIn && request.uri.queryParameters['prefetch'] != 'true') {
      history.add({'id': song[1]});
    }
    final private =
        path.startsWith('/user/') ||
        path.startsWith('/ai/') ||
        path.startsWith('/recommendations/') ||
        path.endsWith('/translation') ||
        const [
          '/auth/me',
          '/auth/logout',
          '/music/liked',
          '/music/recently-played',
          '/music/recommended',
          '/playlists',
        ].contains(path) ||
        song?[2] == 'like' ||
        path.endsWith('/follow') ||
        path.startsWith('/playlists') && request.method != 'GET' ||
        playlists.any((p) => path == '/playlists/${p['id']}');
    // The real site knows best what it tells a guest.
    if (!private || !loggedIn && live != null && request.method == 'GET') return _fromLive(request, response, no);
    if (!loggedIn) return no(401, 'Please log in.');

    if (song != null) {
      liked.removeWhere((t) => t['id'] == song[1]);
      if (request.method == 'POST') liked.insert(0, {...await _track(song[1]!), 'isLiked': true});
      return ok(null);
    }
    if (path.endsWith('/translation')) {
      return ok({
        'lines': [
          for (var i = 0; i < 200; i++) {'latin': 'Line $i in Latin letters', 'meaning': 'What line $i means'},
        ],
      });
    }
    // Something to recommend: songs that went through here.
    final some = [..._tracks.values.take(20)];
    Json make(String title, List<Json> tracks, [Json more = const {}]) {
      final list = <String, Object?>{'id': 'p${++_made}', 'title': title, 'owner': user['username'], 'tracks': tracks};
      playlists.insert(0, list..addAll(more));
      return list;
    }

    switch (call) {
      case 'GET /auth/me':
        return ok(_me);
      case 'PUT /user/profile':
        return ok(_me..addAll(json));
      case 'GET /user/mood' || 'POST /user/mood' || 'DELETE /user/mood':
        if (request.method != 'GET') _mood = json['mood'];
        return ok({'mood': _mood});
      case 'GET /user/preferences' || 'POST /user/preferences':
        if (request.method == 'POST') _taste = json;
        return ok(_taste);
      case 'GET /user/stats' || 'GET /user/wrapped':
        final month = request.uri.queryParameters['month'];
        if (month != null && month != DateTime.now().toIso8601String().substring(0, 7)) {
          return ok({'plays': 0, 'skips': 0});
        }
        return ok({
          ...year,
          'topTracks': [
            for (final (i, t) in some.take(5).indexed) {'track': t, 'plays': 40 - i * 7},
          ],
        });
      case 'GET /music/recommended':
        return ok({'basis': 'history', 'tracks': some});
      case 'GET /recommendations/discover' || 'GET /recommendations/songs':
        return ok(some.reversed.toList());
      case 'GET /recommendations/albums' || 'GET /recommendations/artists':
        return ok(<Object>[]);
      case 'GET /ai/recommendations':
        return ok([
          for (final t in some) {'trackId': t['id'], 'score': .87, 'reason': 'You play a lot of film music'},
        ]);
      case 'POST /ai/playlist/generate':
        final prompt = '${json['prompt']}';
        await Future<void>.delayed(const Duration(seconds: 4));
        if (!prompt.contains(' ')) return ok({'playlistId': null, 'message': 'That says nothing about music.'});
        final list = make('${json['playlistName'] ?? 'Made from: $prompt'}', some);
        return ok({'playlistId': list['id'], 'title': list['title'], 'trackCount': some.length});
      case 'POST /playlists':
        return ok(make('${json['title']}', [], json));
      case 'POST /playlists/import/link':
        final into = playlists.where((p) => p['id'] == json['playlistId']).firstOrNull ?? make('Imported', []);
        (into['tracks']! as List).addAll(some.take(9));
        return ok({
          'playlist': into,
          'total': 10,
          'added': 9,
          'mayHaveMore': true,
          'unmatched': [
            {'title': 'A song nobody has', 'artist': 'Someone'},
          ],
        });
      case 'POST /playlists/import/screenshot':
        await Future<void>.delayed(const Duration(seconds: 3));
        // The first read is refused once, as by a busy reader.
        if (_busy) {
          _busy = false;
          return no(503, 'The screenshot reader is busy right now. Try again in a minute.');
        }
        return ok({
          'songs': [
            for (final t in some) {'title': t['title'], 'artist': 'Someone'},
            {'title': 'A song nobody has', 'artist': 'Someone'},
          ],
        });
      case 'POST /auth/logout':
        access.remove(token);
        return ok(null);
      case 'GET /music/liked':
        final ask = request.uri.queryParameters, size = int.parse(ask['limit'] ?? '50');
        return ok([...liked.skip((int.parse(ask['page'] ?? '1') - 1) * size).take(size)]);
      case 'GET /music/recently-played':
        final ids = {for (final h in history.reversed) '${h['id']}'};
        return ok([for (final id in ids.take(50)) await _track(id)]);
      case 'GET /playlists':
        return ok([
          for (final p in playlists) {...p}..remove('tracks'),
        ]);
    }
    if (RegExp(r'^/playlists/([^/]+)/import/songs$').firstMatch(path) case final of?) {
      final into = playlists.firstWhere((p) => p['id'] == of[1])['tracks'] as List<Json>;
      final asked = (json['songs'] as List).cast<Json>();
      final found = [for (final song in asked) ?_tracks.values.where((t) => t['title'] == song['title']).firstOrNull];
      into.addAll(found);
      return ok({
        'added': found.length,
        'matched': found.length,
        'unmatched': [
          for (final song in asked)
            if (!found.any((t) => t['title'] == song['title'])) song,
        ],
      });
    }
    if (RegExp(r'^/playlists/([^/]+)(/tracks(?:/(.+))?)?$').firstMatch(path) case final of?) {
      final list = playlists.firstWhere((p) => p['id'] == of[1]), tracks = list['tracks'] as List<Json>;
      switch ((request.method, of[2], of[3])) {
        case ('PUT', null, _):
          list.addAll(json);
        case ('DELETE', null, _):
          playlists.remove(list);
        case ('POST', _, _):
          tracks.add(await _track('${json['trackId']}'));
        case ('PUT', _, 'order'):
          list['tracks'] = [for (final id in json['trackIds'] as List) tracks.firstWhere((t) => t['id'] == id)];
        case ('DELETE', _, final id):
          tracks.removeWhere((t) => t['id'] == id);
      }
      return ok(list);
    }
    if (path.endsWith('/follow')) return ok(null);
    reports.add({'path': path, ...json});
    return ok(null);
  }

  final _tracks = <String, Json>{};

  Future<Json> _track(String id) async => _tracks[id] ?? {'id': id, 'title': 'Song $id'};

  Future<void> _fromLive(HttpRequest request, HttpResponse response, Future<void> Function(int, String) no) async {
    if (live == null) return no(404, 'Not in this test: ${request.uri.path}');
    final client = HttpClient();
    final answer = await (await client.openUrl('GET', Uri.parse('$live${request.uri}'))).close();
    final text = await utf8.decodeStream(answer);
    client.close();
    response.statusCode = answer.statusCode;
    Object? json;
    try {
      json = jsonDecode(text);
    } catch (_) {
      return no(answer.statusCode == 200 ? 502 : answer.statusCode, 'The real site sent no JSON.');
    }
    final data = json is Json ? json['data'] : null;
    final songs = data is List ? data : (data is Json ? data['tracks'] ?? const [] : const []) as List;
    var left = broken;
    for (final t in songs.whereType<Json>().where((t) => t['audioUrl'] is String)) {
      _tracks['${t['id']}'] = t;
      if (left-- > 0) t['audioUrl'] = 'https://aac.saavncdn.com/000/missing_320.mp4';
    }
    return _json(response, json!);
  }
}
