import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:musify/api.dart';
import 'package:musify/engine.dart';
import 'package:musify/models.dart';
import 'package:musify/play_queue.dart';
import 'package:musify/player.dart';
import 'package:musify/store.dart';

const quarter = Duration(milliseconds: 250);
Duration sec(num s) => Duration(milliseconds: (s * 1000).round());

Track song(String id) => Track({
  'id': id,
  'title': 'Song $id',
  'duration': 100,
  'audioUrl': 'https://cdn.test/${id}_320.mp4',
  'album': {'id': 'al'},
});
List<Track> songs(String ids) => [for (final id in ids.split('')) song(id)];
String nameOf(Uri url) => url.pathSegments.last.split('_').first;

/// Plays without sound, as fast as the test's clock.
class FakeEngine implements Engine {
  final log = <String>[];

  /// The songs that were loaded to play, without those that were only got ready.
  Iterable<String> get played => log.where((line) => !line.startsWith('ready'));
  final broken = <String>{};
  bool offline = false, refuses = false, sounding = false, blending = false;
  String? prepared;

  @override
  Duration position = Duration.zero;
  @override
  Duration? duration = sec(100);
  @override
  bool buffering = false, ahead = true;
  @override
  int quality = 320;
  @override
  bool get nextReady => prepared != null;
  @override
  void dropNext() => prepared = null;

  @override
  void Function() onChange = () {}, onEnd = () {}, onBreak = () {}, onStop = () {};
  @override
  void Function({required bool taken}) onInterrupt = ({required taken}) {};

  @override
  Future<bool> claim() async => !refuses;
  @override
  Future<bool> prepare(Uri url) async {
    if (offline || blending || broken.contains(nameOf(url))) return false;
    prepared = nameOf(url);
    log.add('ready $prepared');
    return true;
  }

  @override
  Future<void> load(Uri url, {Duration at = Duration.zero, Duration? fade}) async {
    final id = nameOf(url);
    sounding = false;
    if (prepared != id) await Future<void>.delayed(const Duration(milliseconds: 100));
    if (offline || broken.contains(id)) throw const HttpException('no song');
    log.add(
      '$id${at > Duration.zero ? ' at ${at.inSeconds}' : ''}${prepared == id && fade != null ? ' fade ${fade.inSeconds}' : ''}',
    );
    prepared = null;
    position = at;
  }

  @override
  void play() => sounding = true;
  @override
  void pause() => sounding = false;
  @override
  Future<void> seek(Duration to) async => position = to;
  @override
  Future<void> stop() async => sounding = false;
}

class FakeApi implements Api {
  final reports = <String>[], asked = <String>[];
  bool refuses = false;
  List<Track> similar = [];

  @override
  Future<dynamic> get(String path, [Map<String, String>? query]) async {
    if (path == '/music/autoplay') {
      final exclude = query!['exclude']!.split(',');
      return [
        for (final t in similar)
          if (!exclude.contains(t.id)) t.json,
      ];
    }
    asked.add(path);
    if (refuses) throw const ApiError(503, 'Music catalog is temporarily unavailable.');
    if (path.endsWith('/stream')) return {'url': 'https://cdn.test/${path.split('/')[3]}_320.mp4'};
    throw const ApiError(404, 'no');
  }

  @override
  void report(String method, String path, [Json? body]) =>
      reports.add([path, body?['trackId'], body?['sessionDuration'] ?? body?['skipTime']].nonNulls.join(' '));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Remembers between "restarts", without the disk.
class FakeStore implements Store {
  final _files = <String, String>{};
  @override
  Json read(String name) => jsonDecode(_files[name] ?? '{}') as Json;
  @override
  Future<void> write(String name, Json value) async => _files[name] = jsonEncode(value);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late FakeStore store;
  late FakeEngine engine;
  late FakeApi api;
  late Player player;

  Player open() => Player(api, store, engine, online: (_) async => !engine.offline, waits: const [1, 2, 4]);

  setUp(() {
    store = FakeStore();
    engine = FakeEngine();
    api = FakeApi();
    player = open();
  });

  /// Lets time pass, with the song playing if it does.
  Future<void> pass(WidgetTester t, num seconds) async {
    for (var left = sec(seconds); left > Duration.zero; left -= quarter) {
      if (engine.sounding && engine.position < engine.duration!) {
        engine.position += quarter;
        if (engine.position >= engine.duration!) engine.onEnd();
      }
      await t.pump(quarter);
    }
  }

  void check(String description, Future<void> Function(WidgetTester t) body) => testWidgets(description, (t) async {
    await body(t);
    player.pause();
    await t.pump(const Duration(minutes: 5));
  });

  check('plays on through the list, with each next song ready as soon as this one can spare the connection', (t) async {
    engine.ahead = false;
    player.playFrom('Album', song('a'), songs('abcde'));
    await pass(t, 1);
    expect((engine.log.single, engine.sounding, player.waiting), ('a', true, false));
    await pass(t, 20);
    expect(engine.log, ['a'], reason: 'this song needs the connection itself');
    engine.ahead = true;
    await pass(t, 1);
    expect(engine.log, ['a', 'ready b']);
    engine.ahead = false;
    await pass(t, 79);
    expect(engine.log, ['a', 'ready b', 'b fade 0'], reason: 'taken over just before the end, without a cut');
    expect(player.current?.id, 'b');
    expect(api.reports, ['/music/tracks/a/stream', '/user/history a 100', '/music/tracks/b/stream']);
  });

  check('a skip goes straight to the next song, and the one after it is ready a moment later', (t) async {
    player.playFrom('Album', song('a'), songs('abcde'));
    await pass(t, 1);
    unawaited(player.next());
    await t.pump(const Duration(milliseconds: 10));
    expect((engine.log.last, engine.sounding), ('b fade 0', true), reason: 'nothing to load any more');
    await pass(t, 1);
    expect(engine.prepared, 'c');
    player.edit((q) => q.add(song('x')));
    await pass(t, 1);
    expect(engine.prepared, 'x', reason: 'it comes first now');
  });

  check('a next song that was lost with its connection is got ready again', (t) async {
    player.playFrom('Album', song('a'), songs('abcde'));
    await pass(t, 1);
    engine.dropNext();
    await pass(t, 1);
    expect(engine.log, ['a', 'ready b', 'ready b']);
  });

  check('on a slow connection, or to save data, the next song waits for the last half minute', (t) async {
    player = Player(api, store, engine, online: (_) async => true, bitrate: () async => 160);
    player.playFrom('Album', song('a'), songs('abcde'));
    await pass(t, 68);
    expect(engine.log, ['a']);
    await pass(t, 4);
    expect(engine.log, ['a', 'ready b']);
  });

  check('a short song blends too, although the next one can\'t be got ready during the blend before', (t) async {
    player.crossfade = sec(6);
    engine
      ..duration = sec(20)
      ..blending = true;
    player.playFrom('', song('a'), songs('ab'));
    await pass(t, 6);
    engine.blending = false;
    await pass(t, 9);
    expect(engine.log, ['a', 'ready b', 'b fade 6']);
  });

  check('crossfade starts that many seconds early', (t) async {
    player.crossfade = sec(6);
    player.playFrom('Album', song('a'), songs('abcde'));
    await pass(t, 94.25);
    expect(engine.log, ['a', 'ready b', 'b fade 6']);
    expect(open().crossfade, sec(6), reason: 'remembered');
  });

  check('the quality you choose counts from the next song. Without one, the connection decides', (t) async {
    player = Player(api, store, engine, online: (_) async => true, bitrate: () async => 160);
    player.playFrom('Album', song('a'), songs('abcde'));
    await pass(t, 75);
    expect((player.quality, engine.quality, engine.prepared), (0, 160, 'b'));
    player.quality = 96;
    expect(engine.prepared, null, reason: 'it was loaded in the wrong size');
    await pass(t, 30);
    expect((player.current?.id, engine.quality, open().quality), ('b', 96, 96));
  });

  check('the sleep timer stops the music after some minutes, or with the end of the song', (t) async {
    player.playFrom('Album', song('a'), songs('abcde'));
    player.sleep(after: sec(30));
    await pass(t, 29);
    expect((player.playing, player.sleepAt == null), (true, false));
    await pass(t, 2);
    expect((player.playing, player.sleepAt, player.current?.id), (false, null, 'a'));

    player
      ..crossfade = sec(6)
      ..sleep(atEnd: true);
    unawaited(player.play());
    await pass(t, 80);
    expect((player.playing, engine.sounding, player.sleepAtEnd), (false, false, false));
    expect((player.current?.id, player.position.value), ('a', Duration.zero));
    expect(api.reports.last, '/user/history a 100');
    unawaited(player.play());
    await pass(t, 105);
    expect(player.current?.id, 'b', reason: 'the timer is for once');

    player.sleep(after: sec(30));
    player.sleep();
    await pass(t, 40);
    expect(player.playing, true, reason: 'turned off');
  });

  check('a skipped song is reported with what was heard of it, not with jumps', (t) async {
    player.playFrom('Album', song('a'), songs('abcde'));
    await pass(t, 6);
    unawaited(player.seek(sec(60)));
    await pass(t, 4);
    unawaited(player.next());
    await pass(t, 1);
    expect(api.reports, ['/music/tracks/a/stream', '/user/skip a 10', '/music/tracks/b/stream']);
    unawaited(player.next());
    await pass(t, 1);
    expect(api.reports.where((r) => r.contains('skip b')), isEmpty, reason: 'barely heard');
  });

  check('five broken songs in a row stop with a message', (t) async {
    final said = <String>[];
    player.say = said.add;
    engine.broken.addAll('abcde'.split(''));
    player.playFrom('Album', song('a'), songs('abcdefgh'));
    await pass(t, 10);
    expect((player.current?.id, player.playing, player.waiting), ('e', false, false));
    expect(player.error, "This track can't be played right now.");
    expect(said.length, 4);

    // Four broken ones, a good one, and the count starts again.
    engine.broken.remove('e');
    player.playFrom('Album', song('a'), songs('abcdefgh'));
    await pass(t, 10);
    expect((player.current?.id, player.playing, player.error), ('e', true, null));
  });

  check('a song Musify has no address for is skipped at once', (t) async {
    api.refuses = true;
    player.playFrom('Album', Track(const {'id': 'x', 'title': 'Gone'}), [
      Track(const {'id': 'x', 'title': 'Gone'}),
      song('b'),
    ]);
    await pass(t, 1);
    expect((player.current?.id, engine.sounding), ('b', true));
    expect(api.asked.where((p) => p.contains('/x/')).length, 1);
  });

  check('a lost connection: waits, then goes on at the same spot', (t) async {
    player.playFrom('Album', song('a'), songs('abcde'));
    await pass(t, 42);
    final at = player.position.value;
    engine
      ..offline = true
      ..sounding = false
      ..onBreak();
    await pass(t, 2);
    expect((player.playing, player.waiting, player.current?.id), (true, true, 'a'));
    engine.offline = false;
    await pass(t, 5);
    expect(engine.played.last, 'a at ${at.inSeconds}');
    expect((engine.sounding, player.waiting), (true, false));
    expect(api.reports, ['/music/tracks/a/stream'], reason: 'still the same play');
  });

  check('no connection for long: stops with a message, and Play tries again from there', (t) async {
    player.playFrom('Album', song('a'), songs('abcde'));
    await pass(t, 20);
    engine
      ..offline = true
      ..sounding = false
      ..onBreak();
    await pass(t, 10);
    expect((player.playing, player.current?.id), (false, 'a'));
    expect(player.error, 'The connection was lost. Press play to try again.');
    engine.offline = false;
    unawaited(player.play());
    await pass(t, 1);
    expect((engine.sounding, player.error), (true, null));
    expect(player.position.value.inSeconds, inInclusiveRange(19, 21));
  });

  check('after being killed: the same song and second, paused, until you press play', (t) async {
    player.playFrom('Liked Songs', song('b'), songs('abcde'));
    player.add(song('x'));
    await pass(t, 33);
    player.pause();
    engine = FakeEngine();
    player = open();
    expect((player.current?.id, player.playing, player.position.value.inSeconds), ('b', false, 32));
    expect((player.queue.source, player.queue.next?.id, engine.log.length), ('Liked Songs', 'x', 0));
    unawaited(player.seek(sec(50)));
    unawaited(player.play());
    await pass(t, 1);
    expect(engine.played, ['b at 50']);
  });

  check('a call pauses and gives the sound back; paused during the call, it stays paused', (t) async {
    player.playFrom('Album', song('a'), songs('abcde'));
    await pass(t, 5);
    engine.onInterrupt(taken: true);
    expect((engine.sounding, player.playing, player.waiting), (false, true, true));
    engine.onInterrupt(taken: false);
    expect((engine.sounding, player.waiting), (true, false));

    engine.onInterrupt(taken: true);
    player.pause();
    engine.onInterrupt(taken: false);
    expect((engine.sounding, player.playing), (false, false));

    engine.refuses = true;
    unawaited(player.play());
    await pass(t, 1);
    expect((player.playing, player.error), (false, "Can't play during a call. Press play to try again."));
  });

  check('unplugged headphones or another player pause it', (t) async {
    player.playFrom('Album', song('a'), songs('abcde'));
    await pass(t, 5);
    engine.onStop();
    expect((engine.sounding, player.playing), (false, false));
  });

  check('previous starts the song over after 3 seconds, before that it goes back', (t) async {
    player.playFrom('Album', song('b'), songs('abcde'));
    await pass(t, 5);
    unawaited(player.previous());
    expect((player.current?.id, engine.position), ('b', Duration.zero));
    unawaited(player.previous());
    await pass(t, 1);
    expect(player.current?.id, 'a');
  });

  check('repeat one plays the song again', (t) async {
    player
      ..playFrom('Album', song('a'), songs('abcde'))
      ..edit((q) => q.repeat = RepeatMode.one);
    await pass(t, 105);
    expect((player.current?.id, player.position.value.inSeconds < 10), ('a', true));
    expect(engine.log, ['a']);
    expect(api.reports.last, '/user/history a 100');
  });

  check('similar songs follow before the list runs out, and never twice', (t) async {
    api.similar = songs('abxyz');
    player.playFrom('Album', song('a'), songs('ab'));
    await pass(t, 1);
    expect([for (final t in player.queue.upcoming) t.id], ['b', 'x', 'y', 'z']);
    expect(player.queue.recommended, {'x', 'y', 'z'});
  });

  check('without similar songs the list starts over', (t) async {
    player.playFrom('Album', song('b'), songs('ab'));
    await pass(t, 1);
    unawaited(player.next());
    await pass(t, 1);
    expect((player.current?.id, engine.sounding), ('a', true));
  });

  check('only the last of several quick taps plays', (t) async {
    player.playFrom('Album', song('a'), songs('abcde'));
    unawaited(player.next().timeout(const Duration(milliseconds: 1), onTimeout: () {}));
    player.playFrom('Album', song('d'), songs('abcde'));
    await pass(t, 2);
    expect(engine.played.last, 'd');
    expect(api.reports, ['/music/tracks/d/stream']);
  });

  check('a seek while the song loads counts', (t) async {
    player.playFrom('Album', song('a'), songs('abcde'));
    unawaited(player.seek(sec(30)));
    await pass(t, 1);
    expect(player.position.value.inSeconds, 30);
  });

  check('the lock screen shows the right second after the sound was held up', (t) async {
    final controls = MediaControls(player);
    Duration off() => (controls.playbackState.value.position - engine.position).abs();
    player.playFrom('Album', song('a'), songs('abcde'));
    await pass(t, 20);
    expect(off(), lessThan(sec(1)));
    engine.sounding = false;
    await pass(t, 10);
    engine.sounding = true;
    await pass(t, 1);
    expect(off(), lessThan(sec(1)));
  });

  check('the lock screen gets a real cover, never the white stand-in', (t) async {
    const standIn = 'https://www.jiosaavn.com/_i/3.0/artist-default-music.png';
    final saved = Uri.file('/x/a.jpg', windows: false);
    final controls = MediaControls(player, cover: (url) => url == standIn || url.endsWith('saved.jpg') ? saved : null);
    Uri? shown(String id, String artwork) {
      player.playFrom('Album', Track({...song(id).json, 'artwork': artwork}), []);
      return controls.mediaItem.value?.artUri;
    }

    expect('${shown('a', 'http://c.saavncdn.com/1/A-150x150.jpg')}', 'https://c.saavncdn.com/1/A-500x500.jpg');
    expect(shown('b', 'https://img.test/saved.jpg'), saved);
    expect(shown('c', standIn), null);
  });

  // Android would show its notification again after a log out, and the widget the song.
  check('stopping doesn’t announce the song again', (t) async {
    final controls = MediaControls(player);
    engine.duration = const Duration(milliseconds: 100400);
    player.playFrom('Album', song('a'), songs('abcde'));
    await pass(t, 5);
    final announced = controls.mediaItem.value;
    await player.stop();
    expect(controls.mediaItem.value, same(announced));
  });

  check('logging out stops and forgets', (t) async {
    player.playFrom('Album', song('a'), songs('abcde'));
    await pass(t, 5);
    unawaited(player.clear());
    expect(
      (engine.sounding, player.active, player.current, player.position.value),
      (false, false, null, Duration.zero),
    );
    expect(open().current, null);
  });

  test('a smaller file of the same song', () {
    expect('${atBitrate(Uri.parse('https://cdn.test/a/b_320.mp4'), 160)}', 'https://cdn.test/a/b_160.mp4');
    expect('${atBitrate(Uri.file('/x/b_320.mp4', windows: false), 160)}', 'file:///x/b_320.mp4');
  });
}
