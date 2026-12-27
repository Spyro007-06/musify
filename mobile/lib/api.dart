import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'models.dart';

/// The website's address in front of the backend. For tests: --dart-define=API=http://10.0.2.2:8787/api
const apiAddress = String.fromEnvironment('API', defaultValue: 'https://musify-adv.vercel.app/api');

/// For links that others can open.
final website = Uri.parse(apiAddress).origin;

/// This app's version, as in pubspec.yaml.
const version = '0.4.0';

class ApiError implements Exception {
  const ApiError(this.status, this.message);

  /// 0 when no answer came: no internet, or a timeout.
  final int status;
  final String message;

  @override
  String toString() => message;
}

/// Where the login is kept between starts.
typedef Vault = ({Future<String?> Function() read, Future<void> Function(String? value) write});

/// Talks to the backend and keeps the login alive, by the website's rules (frontend/lib/api/client.ts).
/// Listeners hear about every login and logout.
class Api extends ChangeNotifier {
  Api(this.address, this.vault, {this.wakeUpWaits = const [2, 4, 8, 15, 30]});

  final String address;
  final Vault vault;

  /// Seconds between tries while the backend wakes up. It sleeps when nobody uses it, and that shows as a 502.
  final List<int> wakeUpWaits;

  final _http = HttpClient()..connectionTimeout = const Duration(seconds: 15);

  /// True while the backend seems to be asleep and someone has waited for it for four seconds.
  final slow = ValueNotifier(false);
  int _waiting = 0;

  /// When the backend last answered. It falls asleep after 15 quiet minutes.
  var _awake = DateTime(0);

  /// False from a request that got no answer until the next one that does.
  final reached = ValueNotifier(true);

  User? user;
  bool get loggedIn => user != null;

  /// Replaced on logout, so an answer that arrives late can't log you in again.
  var _cookies = <String, String>{};
  String? _access;
  DateTime _accessEnds = DateTime(0);
  String? _csrf;
  Future<void>? _renewal;

  Future<dynamic> get(String path, [Map<String, String>? query]) async =>
      (await _request('GET', path, query: query))['data'];
  Future<dynamic> post(String path, [Json? body]) async => (await _request('POST', path, body: body))['data'];
  Future<dynamic> put(String path, [Json? body]) async => (await _request('PUT', path, body: body))['data'];
  Future<dynamic> delete(String path) async => (await _request('DELETE', path))['data'];

  /// What you listened to, for the recommendations. Never worth an error, and guests have no history.
  void report(String method, String path, [Json? body]) {
    if (loggedIn) unawaited(_request(method, path, body: body).then<void>((_) {}, onError: (Object _) {}));
  }

  Future<void> restore() async {
    try {
      final saved = jsonDecode(await vault.read() ?? '{}') as Json;
      if (saved['user'] is! Json || saved['refresh'] == null) return;
      user = User(saved['user'] as Json);
      _cookies['refreshToken'] = saved['refresh'] as String;
      _access = saved['access'] as String?;
      _accessEnds = DateTime.fromMillisecondsSinceEpoch(saved['ends'] as int? ?? 0);
    } catch (_) {
      // The phone can't read it any more (a restored backup, a new lock screen): log in again.
    }
  }

  Future<void> login(String identifier, String password) async {
    final who = identifier.trim();
    await _open(await post('/auth/login', {who.contains('@') ? 'email' : 'username': who, 'password': password}));
  }

  /// False when the account was made, but still needs a login.
  Future<bool> signUp({
    required String email,
    required String username,
    required String password,
    String? displayName,
  }) async {
    final data = await post('/auth/signup', {
      'email': email,
      'username': username,
      'password': password,
      'displayName': ?displayName,
      'role': 'USER',
    });
    if (data is! Json || data['accessToken'] == null) return false;
    await _open(data);
    return true;
  }

  /// Emails a code for a new password, if the address has an account.
  Future<void> sendCode(String email) => post('/auth/forgot-password', {'email': email});

  /// The right code gives this. It lets you set a new password once, within ten minutes.
  String? _resetToken;

  Future<void> checkCode(String email, String code) async =>
      _resetToken = (await post('/auth/verify-reset-code', {'email': email, 'code': code}))['resetToken'] as String;

  Future<void> setPassword(String password) async =>
      _open(await post('/auth/new-password', {'resetToken': _resetToken, 'password': password}));

  /// The version that the website offers.
  Future<String> newestVersion() async {
    final request = await _http.getUrl(Uri.parse(address).resolve('/musify-beta.json'));
    return (jsonDecode(await utf8.decodeStream(await request.close())) as Json)['version'] as String;
  }

  Future<void> logout() async {
    try {
      await post('/auth/logout').timeout(const Duration(seconds: 5));
    } catch (_) {
      // Without a connection the login is still forgotten here.
    }
    await _close();
  }

  /// After you changed your profile.
  Future<void> updateUser(Json changes) async {
    if (user == null) return;
    user = User({...user!.json, ...changes});
    await _save();
    notifyListeners();
  }

  Future<void> _open(Object? data) async {
    if (data is! Json || data['accessToken'] is! String) throw _unexpected;
    if (data['user'] is Json) user = User(data['user'] as Json);
    _access = data['accessToken'] as String;
    _accessEnds = DateTime.now().add(Duration(seconds: (data['expiresIn'] as num?)?.toInt() ?? 3600));
    // It belongs to the old login key.
    _csrf = null;
    await _save();
    notifyListeners();
  }

  Future<void> _close() async {
    user = null;
    _access = null;
    _csrf = null;
    _cookies = {};
    await _save();
    notifyListeners();
  }

  Future<void> _save() async {
    try {
      await vault.write(
        user == null
            ? null
            : jsonEncode({
                'user': user,
                'refresh': _cookies['refreshToken'],
                'access': _access,
                'ends': _accessEnds.millisecondsSinceEpoch,
              }),
      );
    } catch (_) {
      // The login then lasts until the app closes.
    }
  }

  /// Renews the login. A login key works once, so all requests share one renewal.
  Future<void> _renew() => _renewal ??= () async {
    final cookies = _cookies;
    try {
      final data = (await _request('POST', '/auth/refresh', body: {}))['data'];
      if (identical(cookies, _cookies)) await _open(data);
    } on ApiError catch (e) {
      // Only a refusal ends the login. No connection, a sleeping backend or "too many requests" don't.
      if ((e.status == 400 || e.status == 401) && identical(cookies, _cookies)) await _close();
    }
  }().whenComplete(() => _renewal = null);

  Future<Json> _request(String method, String path, {Map<String, String>? query, Json? body}) async {
    _waiting++;
    final alarm = Timer(const Duration(seconds: 4), () {
      // When it's awake, a slow answer (a search by lyrics, say) isn't worth a notice.
      slow.value = DateTime.now().difference(_awake) > const Duration(minutes: 10);
    });
    try {
      return await _ask(method, path, query: query, body: body, retry: true);
    } finally {
      alarm.cancel();
      if (--_waiting == 0) slow.value = false;
    }
  }

  Future<Json> _ask(String method, String path, {Map<String, String>? query, Json? body, required bool retry}) async {
    final isAuth = path.startsWith('/auth/') && path != '/auth/logout' && path != '/auth/me';
    // A minute early, so it doesn't run out on the way.
    final renewAt = _accessEnds.subtract(const Duration(minutes: 1));
    if (!isAuth && loggedIn && retry && DateTime.now().isAfter(renewAt)) await _renew();

    final access = isAuth ? null : _access;
    if (method != 'GET') _csrf ??= (await _send('GET', '/auth/csrf')).$2['csrfToken'] as String?;
    final (status, json) = await _send(method, path, query: query, body: body, access: access);
    if (status < 300) return json;

    final problem = jsonList(json['errors']).firstOrNull?['message'] ?? json['message'];
    final message = '${problem ?? 'Request failed with status $status'}';
    if (retry && status == 401 && !isAuth && loggedIn) {
      // Another request may have renewed it since this one left.
      if (access == _access) await _renew();
      if (_access != null && _access != access) return _ask(method, path, query: query, body: body, retry: false);
    }
    if (retry && status == 403 && message.toLowerCase().contains('csrf')) {
      _csrf = null;
      return _ask(method, path, query: query, body: body, retry: false);
    }
    throw ApiError(status, message);
  }

  Future<(int, Json)> _send(
    String method,
    String path, {
    Map<String, String>? query,
    Json? body,
    String? access,
  }) async {
    final url = Uri.parse('$address$path').replace(queryParameters: query);
    final cookies = _cookies;
    // What would count twice if the backend got it after all isn't sent again.
    final once =
        method == 'POST' &&
        (path == '/auth/signup' ||
            path == '/playlists' ||
            path.contains('/import/') ||
            path.startsWith('/ai/') ||
            path.startsWith('/user/'));
    // Screenshots take long to send, and matching a hundred songs takes long to answer.
    final patience = Duration(minutes: path.contains('/import/') ? 3 : 1);
    for (var attempt = 0; ; attempt++) {
      final int status;
      final String text;
      try {
        final request = await _http.openUrl(method, url);
        request.headers
          ..set('accept', 'application/json')
          ..contentType = ContentType.json;
        if (cookies.isNotEmpty) {
          request.headers.set('cookie', cookies.entries.map((c) => '${c.key}=${c.value}').join('; '));
        }
        if (access != null) request.headers.set('authorization', 'Bearer $access');
        if (method != 'GET' && _csrf != null) request.headers.set('x-csrf-token', _csrf!);
        if (body != null) request.add(utf8.encode(jsonEncode(body)));
        final response = await request.close().timeout(patience);
        text = await utf8.decodeStream(response).timeout(const Duration(seconds: 30));
        status = response.statusCode;
        for (final cookie in response.headers['set-cookie'] ?? const <String>[]) {
          final pair = cookie.split(';').first;
          final at = pair.indexOf('=');
          if (at > 0) cookies[pair.substring(0, at).trim()] = pair.substring(at + 1).trim();
        }
      } on TimeoutException {
        reached.value = false;
        throw const ApiError(0, 'Musify is taking too long to answer. Please try again.');
      } on IOException {
        // The phone may have kept a connection that died in its sleep: a new one is worth one try.
        if (method == 'GET' && attempt == 0) continue;
        reached.value = false;
        throw const ApiError(0, "Can't reach Musify. Check your internet connection.");
      }
      final busy = const [502, 503, 504].contains(status);
      Json? json;
      try {
        json = text.isEmpty && !busy ? {} : jsonDecode(text) as Json;
      } catch (_) {
        // Not from Musify: the login page of a public Wi-Fi, or an error page on the way.
      }
      final awake = json != null && (!busy || json['success'] != null);
      _awake = awake ? DateTime.now() : DateTime(0);
      reached.value = awake;
      if (awake) slow.value = false;
      // When Musify itself says that it can't right now, one more try is enough, as on the website.
      if (busy && !once && attempt < (awake ? 1 : wakeUpWaits.length)) {
        await Future<void>.delayed(Duration(seconds: wakeUpWaits[attempt]));
        continue;
      }
      if (json == null && status < 300) throw _unexpected;
      return (status, json ?? <String, dynamic>{});
    }
  }
}

const _unexpected = ApiError(0, "Can't reach Musify. Your network may want you to log in first.");
