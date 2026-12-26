import 'dart:async';
import 'dart:convert';
import 'dart:io';

typedef Json = Map<String, dynamic>;

/// Stands in for the backend, in tests and to try the app without a real account:
///
///     dart run test/fake_backend.dart
///     flutter run --dart-define=API=http://10.0.2.2:8787/api
///
/// Accounts, likes, playlists and history live in its memory. Search, albums and artists come from the real site.
Future<void> main() async {
  final backend = FakeBackend(live: 'https://musify-adv.vercel.app');
  await backend.start(8787);
  stdout.writeln('Fake backend on http://127.0.0.1:8787/api. Log in as "listener" with "${FakeBackend.password}".');
  // Settings for a test run: POST /fake?down=3, ?expired=1, ?refused=1, ?broken=5, ?portal=1, ?newest=9.0.0
}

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
      return {'user': user, 'accessToken': 'access-$n', 'expiresIn': lasts};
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
        const ['/auth/me', '/auth/logout', '/music/liked', '/music/recently-played', '/playlists'].contains(path) ||
        song?[2] == 'like' ||
        path.endsWith('/follow') ||
        playlists.any((p) => path == '/playlists/${p['id']}');
    if (!private) return _fromLive(request, response, no);
    if (!loggedIn) return no(401, 'Please log in.');

    if (song != null) {
      liked.removeWhere((t) => t['id'] == song[1]);
      if (request.method == 'POST') liked.insert(0, {...await _track(song[1]!), 'isLiked': true});
      return ok(null);
    }
    switch (call) {
      case 'GET /auth/me':
        return ok(user);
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
    if (request.method == 'GET') return ok(playlists.firstWhere((p) => path == '/playlists/${p['id']}'));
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
