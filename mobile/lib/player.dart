import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';

import 'api.dart';
import 'engine.dart';
import 'models.dart';
import 'play_queue.dart';
import 'store.dart';

/// What plays, and what comes next. The website's rules (frontend/stores/player-store.ts).
class Player extends ChangeNotifier {
  Player(
    this.api,
    this.store,
    this.engine, {
    this.saved = _notSaved,
    this.online = _songServerAnswers,
    this.bitrate = _best,
    this.waits = const [1, 2, 4, 8, 15, 30, 30, 60, 60, 60],
  }) {
    engine
      ..onChange = _changed
      ..onEnd = (() => next(ended: true))
      ..onBreak = _onBreak
      ..onInterrupt = _onInterrupt
      ..onStop = pause;
    queue.restore(store.read('player'));
    final spot = store.read('position');
    if (current != null && spot['id'] == current!.id) position.value = Duration(milliseconds: spot['ms'] as int? ?? 0);
  }

  final Api api;
  final Store store;
  final Engine engine;

  /// Where a downloaded song is on this phone.
  final Uri? Function(String id) saved;
  final Future<bool> Function(Uri? url) online;

  /// The kbps that the phone's connection is good for.
  final Future<int> Function() bitrate;

  /// Seconds between tries while the connection is gone.
  final List<int> waits;

  /// Shows a message for a moment.
  void Function(String message) say = (_) {};

  final queue = PlayQueue();
  final position = ValueNotifier(Duration.zero);

  /// What the listener wants. While a song loads, or during a call, nothing sounds yet.
  bool playing = false;

  /// From the first play until [stop]: there is something for the notification to control.
  bool active = false;

  /// Why the music stopped by itself.
  String? error;

  Track? get current => queue.current;
  Duration get duration => (_loaded ? engine.duration : null) ?? current?.duration ?? Duration.zero;
  bool get waiting => playing && (_loading || _interrupted || engine.buffering);

  late final Json _settings = store.read('settings');
  void _choose(String setting, int value) {
    _settings[setting] = value;
    unawaited(store.write('settings', _settings));
    notifyListeners();
  }

  /// How long the end of a song overlaps the next one.
  Duration get crossfade => Duration(seconds: _settings['crossfade'] as int? ?? 0);
  set crossfade(Duration value) => _choose('crossfade', value.inSeconds);

  /// In kbps, for songs that start from now on. Zero leaves it to the connection.
  int get quality => _settings['quality'] as int? ?? 0;
  set quality(int value) {
    _choose('quality', value);
    engine.dropNext();
    _nextId = _preparing = null;
  }

  /// When the music stops by itself: at a time, or with the end of a song.
  DateTime? get sleepAt => _sleepAt;
  DateTime? _sleepAt;
  bool get sleepAtEnd => _sleepAtEnd;
  bool _sleepAtEnd = false;
  Timer? _sleep;

  /// Without a time and without [atEnd] it's off.
  void sleep({Duration? after, bool atEnd = false}) {
    _sleep?.cancel();
    _sleep = after == null ? null : Timer(after, _fallAsleep);
    _sleepAt = after == null ? null : DateTime.now().add(after);
    _sleepAtEnd = atEnd;
    if (atEnd) _dropHandover();
    _changed();
  }

  void _fallAsleep() {
    sleep();
    pause();
  }

  /// Goes up with every song that starts, so whatever was still loading before knows it's too late.
  int _turn = 0;
  bool _loaded = false, _loading = false, _interrupted = false;

  /// The song being heard, and how much of it was, for the listening history.
  Track? _hearing;
  Duration _heard = Duration.zero;

  int _breaks = 0, _failures = 0, _ticks = 0, _prepareAgain = 0;
  Timer? _ticker, _handover;

  /// The next song, once the engine has it ready, and the one it's getting ready now.
  String? _nextId, _preparing;
  DateTime _topUpAgain = DateTime(0);
  Future<void>? _refill;
  final _playedIds = <String>[];
  final _addresses = <String, Uri>{};

  // ------ What screens and the notification call ------

  /// Plays [track] out of [from], the list it was picked in. [source] is that list's name.
  void playFrom(String source, Track track, List<Track> from) {
    queue.start(track, context: from, source: source);
    _failures = 0;
    unawaited(_start());
  }

  /// Plays a song from the queue panel.
  void pick(QueueRef ref) {
    if (queue.pick(ref)) unawaited(_start());
  }

  /// False when it plays right away, because nothing else was.
  bool add(Track track) {
    if (current == null) {
      playFrom(track.title, track, [track]);
      return false;
    }
    edit((q) => q.add(track));
    return true;
  }

  /// Changes the order without touching the song that plays.
  void edit(void Function(PlayQueue queue) change) {
    change(queue);
    _save();
    _topUpIfLow();
    _changed();
  }

  void toggle() => playing ? pause() : unawaited(play());

  Future<void> play() async {
    if (current == null || (playing && !_interrupted)) return;
    if (!_loaded && !_loading) return _start(at: position.value, again: _hearing?.id == current!.id);
    playing = active = true;
    _interrupted = false;
    error = null;
    _changed();
    if (await _claim(_turn) && playing && _loaded) engine.play();
  }

  void pause() {
    if (!playing) return;
    playing = _interrupted = false;
    _dropHandover();
    engine.pause();
    _savePosition();
    _changed();
  }

  Future<void> seek(Duration to) async {
    _dropHandover();
    position.value = to;
    _savePosition();
    if (_loaded) await engine.seek(to);
    _changed();
  }

  /// [ended]: it played to its end, rather than being skipped. [fade]: see [Engine.load].
  Future<void> next({bool ended = false, Duration? fade}) async {
    if (current == null) return;
    if (ended && sleepAtEnd) {
      _report(ended: true);
      _fallAsleep();
      return seek(Duration.zero);
    }
    if (queue.repeat == RepeatMode.one) {
      if (ended) _report(ended: true);
      await seek(Duration.zero);
      return play();
    }
    if (!queue.advance()) {
      if (queue.repeat != RepeatMode.all) {
        // Similar songs are normally there by now. This is for when they couldn't be fetched, or are on their way.
        final turn = _turn;
        _loading = true;
        _changed();
        await _topUp();
        if (turn != _turn) return;
        _loading = false;
      }
      if (!queue.advance()) queue.startOver();
      if (current == null) return stop();
    }
    await _start(ended: ended, fade: fade);
  }

  /// The song before. With [restart], a song that has been on for a moment starts over instead.
  Future<void> previous({bool restart = true}) async {
    if (restart && position.value > const Duration(seconds: 3) || !queue.back()) return seek(Duration.zero);
    await _start();
  }

  /// Lets go of the sound and the notification. Play picks the song up where it was.
  Future<void> stop() async {
    _savePosition();
    _turn++;
    playing = active = _loading = _loaded = _interrupted = false;
    _dropHandover();
    _changed();
    await engine.stop();
  }

  /// Forgets everything, on logout.
  Future<void> clear() {
    final stopped = stop();
    sleep();
    queue.restore({});
    position.value = Duration.zero;
    error = null;
    _hearing = null;
    _playedIds.clear();
    _save();
    _changed();
    return stopped;
  }

  void setLiked(String id, {required bool liked}) {
    if (current?.id != id) return;
    queue.current = Track({...current!.json, 'isLiked': liked});
    _save();
    _changed();
  }

  // ------ Playing ------

  Future<void> _start({Duration at = Duration.zero, Duration? fade, bool ended = false, bool again = false}) async {
    final track = current;
    if (track == null) return;
    final turn = ++_turn;
    if (!again) {
      _report(ended: ended);
      _hearing = track;
      _breaks = 0;
    }
    _dropHandover();
    _nextId = _preparing = null;
    playing = active = _loading = true;
    _loaded = _interrupted = false;
    error = null;
    position.value = at;
    _save();
    _savePosition();
    _changed();
    if (!await _claim(turn)) return;
    await _fitQuality();

    var failed = 0, waited = 0;
    while (!_loaded) {
      Uri? url;
      try {
        url = await _address(track, fresh: failed > 0);
        if (turn != _turn) return;
        final from = position.value;
        await engine.load(url, at: from, fade: fade ?? _skipFade);
        if (turn != _turn) return;
        _loaded = true;
        // Moved while it loaded.
        if (position.value != from) await engine.seek(position.value);
      } catch (e) {
        if (turn != _turn) return;
        // A no from Musify is final. Anything else can be an old link, or the connection.
        if (e is ApiError && e.status != 0) return _broken(track);
        final reachable = await online(url);
        if (turn != _turn) return;
        if (reachable) {
          if (++failed == 2) return _broken(track);
        } else if (waited == waits.length) {
          return _give('The connection was lost. Press play to try again.');
        } else {
          await Future<void>.delayed(Duration(seconds: waits[waited++]));
          if (turn != _turn) return;
        }
      }
    }
    _loading = false;
    _failures = 0;
    if (playing && !_interrupted) engine.play();
    _changed();
    if (again) return;
    _playedIds
      ..remove(track.id)
      ..add(track.id);
    // This request is what puts a song in Recently Played.
    api.report('GET', '/music/tracks/${track.id}/stream');
    _topUpIfLow();
  }

  Future<void> _fitQuality() async => engine.quality = quality > 0 ? quality : await bitrate();

  /// Saved on this phone, or else where it streams from.
  Future<Uri> _address(Track track, {bool fresh = false}) async {
    final known = fresh ? null : saved(track.id) ?? _addresses[track.id] ?? _uri(track.audioUrl);
    if (known != null) return known;
    final data = await api.get('/music/tracks/${track.id}/stream', {'prefetch': 'true'});
    final url = data is Json ? _uri(data['url'] ?? data['streamUrl']) : null;
    if (url == null) throw const ApiError(404, 'Playback stream URL unavailable for this track.');
    return _addresses[track.id] = url;
  }

  static Uri? _uri(Object? url) =>
      url is String && url.isNotEmpty ? Uri.tryParse(url.replaceFirst('http:', 'https:')) : null;

  /// Android wants to see the notification before it hands out the sound, so let that go first.
  Future<bool> _claim(int turn) async {
    await Future<void>.delayed(Duration.zero);
    if (await engine.claim()) return true;
    if (turn == _turn) _give("Can't play during a call. Press play to try again.");
    return false;
  }

  void _give(String reason) {
    playing = _loading = _interrupted = false;
    error = reason;
    _savePosition();
    _changed();
  }

  /// Goes on to the next song, but not through the whole queue: five in a row mean it isn't the songs.
  void _broken(Track track) {
    if (queue.repeat == RepeatMode.one || ++_failures == 5) return _give("This track can't be played right now.");
    say('"${track.title}" can\'t be played right now.');
    _hearing = null;
    unawaited(next());
  }

  void _onBreak() {
    _loaded = false;
    if (!playing) return _changed(); // Play loads it again.
    // More than three breaks in one song: it's the song, not the connection.
    if (++_breaks > 3) return _broken(current!);
    unawaited(_start(at: position.value, again: true));
  }

  void _onInterrupt({required bool taken}) {
    if (!playing || taken == _interrupted) return;
    _interrupted = taken;
    _dropHandover();
    if (taken) {
      engine.pause();
    } else if (_loaded) {
      engine.play();
    }
    // It still counts as playing: Android would not let the app start again by itself after the call.
    _changed();
  }

  void _changed() {
    if (playing && _loaded && !_interrupted) {
      _ticker ??= Timer.periodic(const Duration(milliseconds: 250), (_) => _tick());
    } else {
      _ticker?.cancel();
      _ticker = null;
    }
    notifyListeners();
  }

  void _tick() {
    final now = engine.position, step = now - position.value;
    // Bigger steps are jumps, not listening.
    if (step > Duration.zero && step <= const Duration(seconds: 5)) _heard += step;
    position.value = now;
    if (++_ticks % 20 == 0) _savePosition();
    // Android can hold a timer back.
    if (sleepAt != null && !DateTime.now().isBefore(sleepAt!)) return _fallAsleep();

    if (queue.repeat == RepeatMode.one || sleepAtEnd || duration == Duration.zero || _handover != null) return;
    final left = duration - now;
    final blend = duration > crossfade * 3 ? crossfade : Duration.zero;
    // As soon as this song can spare the connection, so a skip is instant too. Who saves data gets it near the end:
    // after a skip to another song it was loaded for nothing.
    final soon = engine.quality == 320 || left <= Duration(seconds: max(30, blend.inSeconds + 5));
    if (soon && engine.ahead || left <= const Duration(seconds: 10)) unawaited(_prepareNext());
    if (!engine.nextReady) return;
    if (blend > Duration.zero) {
      if (left <= blend) unawaited(next(ended: true, fade: left));
    } else if (left <= const Duration(milliseconds: 600)) {
      // A player takes a moment to start. Starting it that much early closes the gap.
      _handover = Timer(left - const Duration(milliseconds: 100), () => next(ended: true, fade: Duration.zero));
    }
  }

  void _dropHandover() {
    _handover?.cancel();
    _handover = null;
  }

  Future<void> _prepareNext() async {
    final track = queue.next;
    if (track == null || track.id == _preparing || _ticks < _prepareAgain) return;
    // The engine lets go of it when its connection breaks.
    if (track.id == _nextId && engine.nextReady) return;
    _preparing = track.id;
    var ready = false;
    try {
      await _fitQuality();
      final url = await _address(track);
      ready = _preparing == track.id && await engine.prepare(url);
    } on Exception {
      // No address. A message has time until its turn comes.
    }
    if (_preparing != track.id) return;
    _preparing = null;
    if (ready) {
      _nextId = track.id;
    } else {
      // Another try in five seconds.
      _prepareAgain = _ticks + 20;
    }
  }

  // ------ Similar songs, history, saving ------

  void _topUpIfLow() {
    if (current == null || queue.repeat == RepeatMode.one || queue.upcoming.length >= 3) return;
    if (_playedIds.isNotEmpty && DateTime.now().isAfter(_topUpAgain)) unawaited(_topUp());
  }

  /// Adds songs like the ones you just heard, so the music goes on after the list you picked.
  Future<void> _topUp() => _refill ??= () async {
    final list = queue.tracks;
    final have = {..._playedIds, for (final t in list) t.id, for (final t in queue.queued) t.id};
    var more = <Track>[];
    try {
      final data = await api.get('/music/autoplay', {
        'seeds': _playedIds.isEmpty ? current!.id : _playedIds.reversed.take(3).join(','),
        'exclude': have.skip(max(0, have.length - 400)).join(','),
      });
      more = [
        for (final t in Track.list(data))
          if (!have.contains(t.id)) t,
      ];
    } on ApiError {
      // Offline: the queue starts over instead.
    }
    _topUpAgain = more.isEmpty ? DateTime.now().add(const Duration(seconds: 30)) : DateTime(0);
    // Another list was picked meanwhile: these don't belong to it.
    if (more.isEmpty || !identical(list, queue.tracks)) return;
    queue.appendRecommended(more);
    _save();
    _changed();
  }().whenComplete(() => _refill = null);

  /// Tells the backend how the last song went, for the recommendations.
  void _report({required bool ended}) {
    final track = _hearing;
    final heard = (_heard.inMilliseconds / 1000).round();
    final longEnough = _heard > const Duration(seconds: 3);
    _heard = Duration.zero;
    if (track == null) return;
    if (ended) {
      api.report('POST', '/user/history', {
        'trackId': track.id,
        'albumId': ?track.album?.id,
        'artistId': ?track.artists.firstOrNull?.id,
        'genre': ?track.genre,
        'sessionDuration': heard,
        'completedSong': true,
        'listenPercentage': 100,
      });
    } else if (longEnough && track.id != current?.id) {
      api.report('POST', '/user/skip', {
        'trackId': track.id,
        'skipTime': heard,
        if (track.duration > Duration.zero) 'duration': track.duration.inSeconds,
      });
    }
  }

  void _save() => unawaited(store.write('player', queue.toJson()));

  void _savePosition() {
    if (current == null) return;
    unawaited(store.write('position', {'id': current!.id, 'ms': position.value.inMilliseconds}));
  }
}

/// A skip to a song that is ready: long enough to cover the moment in which a player starts, too short to hear a blend.
const _skipFade = Duration(milliseconds: 150);

Uri? _notSaved(String id) => null;
Future<int> _best() async => 320;

/// Whether the song server answers at all. If it does, the song is the problem, not the connection.
Future<bool> _songServerAnswers(Uri? url) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  try {
    final host = url == null || url.isScheme('file') ? Uri.parse('https://aac.saavncdn.com/') : url;
    await (await client.headUrl(host)).close().timeout(const Duration(seconds: 8));
    return true;
  } on Exception {
    return false;
  } finally {
    client.close(force: true);
  }
}

/// The notification, the lock screen and headsets.
class MediaControls extends BaseAudioHandler {
  MediaControls(this._player, {this.cover = _notSaved}) {
    _player.addListener(_show);
    _player.position.addListener(_correct);
    _show();
  }

  final Player _player;

  /// The saved copy of a cover on this phone.
  final Uri? Function(String artwork) cover;

  @override
  Future<void> play() => _player.play();
  @override
  Future<void> pause() async => _player.pause();
  @override
  Future<void> skipToNext() => _player.next();
  @override
  Future<void> skipToPrevious() => _player.previous();
  @override
  Future<void> seek(Duration position) => _player.seek(position);
  @override
  Future<void> stop() async {
    await _player.stop();
    await super.stop();
  }

  /// Swiped out of the recent apps: the music plays on, but a paused app goes.
  @override
  Future<void> onTaskRemoved() async {
    if (!_player.playing) await stop();
  }

  /// After a restart of the phone or the app, Android asks what to offer in its media controls.
  @override
  Future<List<MediaItem>> getChildren(String parentMediaId, [Map<String, dynamic>? options]) async =>
      parentMediaId == AudioService.recentRootId ? [?mediaItem.value] : [];

  /// Android counts the seconds by itself, so it has to hear when the sound was held up.
  void _correct() {
    final shown = playbackState.value;
    if (shown.playing && (shown.position - _player.position.value).abs() > const Duration(seconds: 2)) _show();
  }

  void _show() {
    final track = _player.current, shown = mediaItem.value;
    if (track == null) {
      if (shown != null) mediaItem.add(null);
    } else if (track.id != shown?.id ||
        // Without the sound only the catalogue's length is known. Sending that would bring the notification back.
        _player.active && _player.duration != shown?.duration) {
      final online = coverAddress(track.artwork, 500);
      mediaItem.add(
        MediaItem(
          id: track.id,
          title: track.title,
          artist: track.artistNames,
          album: track.album?.title,
          duration: _player.duration,
          artUri: online == null ? null : cover(track.artwork!) ?? online,
        ),
      );
    }
    // Idle ends the service and takes the notification away.
    if (!_player.active) {
      if (playbackState.value.processingState != AudioProcessingState.idle) playbackState.add(PlaybackState());
      return;
    }
    playbackState.add(
      PlaybackState(
        controls: [
          MediaControl.skipToPrevious,
          _player.playing ? MediaControl.pause : MediaControl.play,
          MediaControl.skipToNext,
        ],
        androidCompactActionIndices: const [0, 1, 2],
        systemActions: const {MediaAction.seek},
        processingState: _player.waiting ? AudioProcessingState.buffering : AudioProcessingState.ready,
        playing: _player.playing,
        updatePosition: _player.position.value,
      ),
    );
  }
}
