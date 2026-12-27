import 'dart:convert';
import 'dart:typed_data';

import 'api.dart';
import 'models.dart';

/// Reads the songs off screenshots of a playlist and puts them [into] one of yours, or into a new one called [title].
/// The rules of frontend/lib/playlist-import.ts. Each screenshot comes in the slices that phone.dart cut it into.
///
/// Answers like an import from a link, with two more ways to fall short: `notSent` songs when the connection was lost,
/// and `unread` screenshots with the reason.
Future<Json> importScreenshots(
  Api api,
  List<List<Uint8List>> screenshots, {
  Playlist? into,
  required String title,
  required void Function(String what, int done, int total) tell,
}) async {
  final slices = [
    for (final (i, shot) in screenshots.indexed)
      for (final jpeg in shot) (jpeg: jpeg, shot: i),
  ];
  final songs = <String, Json>{};
  Json? unread;
  for (var i = 0; i < slices.length && unread == null; i += _slicesPerRead) {
    final done = slices[i].shot;
    tell('Reading screenshots', done, screenshots.length);
    try {
      final found = await _patiently(
        () => api.post('/playlists/import/screenshot', {
          'images': [
            for (final slice in slices.skip(i).take(_slicesPerRead))
              {'mimeType': 'image/jpeg', 'data': base64Encode(slice.jpeg)},
          ],
        }),
        (seconds) => tell('The reader is busy, trying again in $seconds s', done, screenshots.length),
      );
      for (final song in jsonList((found as Json)['songs'])) {
        // Screenshots overlap, so songs come twice.
        songs.putIfAbsent(
          '${song['title']}|${song['artist']}'.toLowerCase().replaceAll(RegExp(r'\s+'), ' '),
          () => song,
        );
      }
    } on ApiError catch (e) {
      unread = {'count': screenshots.length - done, 'reason': e.message};
    }
  }
  if (songs.isEmpty) {
    throw ApiError(
      0,
      '${unread?['reason'] ?? 'No songs found in those screenshots. Make sure the song names are readable.'}',
    );
  }

  final playlist =
      into?.json ?? await api.post('/playlists', {'title': title, 'description': 'Imported from screenshots.'}) as Json;
  final all = songs.values.toList(), unmatched = <Json>[];
  var sent = 0, added = 0;
  while (sent < all.length) {
    tell('Matching songs', sent, all.length);
    final batch = {'songs': all.skip(sent).take(_songsPerMatch).toList()};
    Future<dynamic> match() => api.post('${playlistPath(Playlist(playlist).id)}/import/songs', batch);
    try {
      // Songs that are in the playlist already are skipped, so a second try does no harm.
      final result = await match().catchError((Object _) => Future.delayed(const Duration(seconds: 3), match)) as Json;
      added += (result['added'] as num).toInt();
      unmatched.addAll(jsonList(result['unmatched']));
    } on ApiError {
      break;
    }
    sent += (batch['songs']!).length;
  }
  return {
    'playlist': playlist,
    'total': all.length,
    'added': added,
    'unmatched': unmatched,
    'notSent': all.length - sent,
    'unread': ?unread,
  };
}

/// Each read is one call against Gemini's quota per minute.
const _slicesPerRead = 4;

/// The backend takes no more at once.
const _songsPerMatch = 25;

/// Waits out a busy reader or a lost connection. The quota is per minute, so the last wait is worth it.
Future<dynamic> _patiently(Future<dynamic> Function() ask, void Function(int seconds) wait) async {
  for (final pause in const [5, 15, 30, 60]) {
    try {
      return await ask();
    } on ApiError catch (e) {
      if (!const [0, 503, 504].contains(e.status)) rethrow;
    }
    for (var left = pause; left > 0; left--) {
      wait(left);
      await Future<void>.delayed(const Duration(seconds: 1));
    }
  }
  return ask();
}
