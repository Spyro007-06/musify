import 'dart:async';
import 'dart:math';

import 'package:audio_session/audio_session.dart';
import 'package:just_audio/just_audio.dart';

const _second = Duration(seconds: 1);
const _bitrates = [320, 160, 96];

/// JioSaavn keeps every song in three sizes under one name: …_320.mp4, …_160.mp4 and …_96.mp4.
Uri atBitrate(Uri url, int kbps) =>
    url.isScheme('file') ? url : url.replace(path: url.path.replaceFirst(RegExp(r'_(320|160|96)\.mp4$'), '_$kbps.mp4'));

/// Everything that makes sound. Two players take turns: while one plays, the other gets the next song ready. So songs
/// follow each other without a gap, or blend.
class Engine {
  Engine() {
    for (final player in _players) {
      player.processingStateStream.listen((state) => _onState(player, state));
      player.errorStream.listen((_) => _onError(player));
    }
    unawaited(_listenToPhone());
  }

  /// The song is ready, waits for data or goes on.
  void Function() onChange = () {};

  /// The song has played to its end.
  void Function() onEnd = () {};

  /// The song broke off in the middle, usually because the connection was lost.
  void Function() onBreak = () {};

  /// A call takes the sound, or gives it back.
  void Function({required bool taken}) onInterrupt = ({required taken}) {};

  /// Another app plays now, or the headphones were unplugged.
  void Function() onStop = () {};

  final _players = [
    for (var i = 0; i < 2; i++)
      AudioPlayer(
        handleInterruptions: false,
        handleAudioSessionActivation: false,
        // One second of sound is enough to start, as in newer versions of Android's player. This one waits for 2.5.
        audioLoadConfiguration: const AudioLoadConfiguration(
          androidLoadControl: AndroidLoadControl(bufferForPlaybackDuration: _second),
        ),
      ),
  ];
  int _active = 0;
  AudioPlayer get _now => _players[_active];
  AudioPlayer get _spare => _players[1 - _active];

  Uri? _url;
  Uri? _next;

  /// The song in [_now] has loaded.
  bool _ok = false;
  bool _claimed = false;
  Timer? _fade;

  /// The bitrate to load songs in, as long as the connection keeps up with it.
  int quality = _bitrates.first;

  // A weak connection: after two stalls the song goes on in a smaller file. Three smooth songs undo one step.
  int _step = 0, _stalls = 0, _smooth = 0;
  bool _troubled = false;
  Stopwatch? _stall;
  final _sinceSeek = Stopwatch()..start();

  Duration get position => _now.position;
  Duration? get duration => _now.duration;
  bool get buffering => const [ProcessingState.loading, ProcessingState.buffering].contains(_now.processingState);

  /// The next song can start at once.
  bool get nextReady => _next != null;

  /// Half a minute of the song, or the rest of it, is on the phone. So the next one can have the connection.
  bool get ahead {
    final end = duration, loaded = _now.bufferedPosition;
    return end != null && (loaded >= end - _second || loaded - position >= const Duration(seconds: 30));
  }

  Future<void> _listenToPhone() async {
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.music());
    session.becomingNoisyEventStream.listen((_) => onStop());
    session.interruptionEventStream.listen((event) {
      switch (event.type) {
        case AudioInterruptionType.duck:
          break; // Android turns the music down by itself.
        case AudioInterruptionType.pause:
          _claimed = !event.begin;
          onInterrupt(taken: event.begin);
        case AudioInterruptionType.unknown:
          _claimed = false;
          onStop();
      }
    });
  }

  /// Asks Android for the sound. False when it says no, as during a call.
  Future<bool> claim() async {
    if (_claimed) return true;
    final session = await AudioSession.instance;
    // While a request is open, asking again always says yes, even in a call. So close it first.
    await session.setActive(false);
    return _claimed = await session.setActive(true);
  }

  /// The next song has to be loaded again, because [quality] changed.
  void dropNext() => _next = null;

  /// Gets the next song ready. False when that fails, or when both players are still busy blending.
  Future<bool> prepare(Uri url) async {
    if (url == _next) return true;
    if (_fade != null) return false;
    final player = _spare;
    try {
      if (player.playing) await player.pause();
      _next = null;
      await _set(player, url, Duration.zero);
      if (player != _spare) return false;
      _next = url;
      return true;
    } on Exception {
      return false;
    }
  }

  /// Loads [url] in place of the current song, which stops. When the new song was ready and [fade] is given, the current
  /// one fades out for that long instead; with zero it plays its last moments as they are.
  Future<void> load(Uri url, {Duration at = Duration.zero, Duration? fade}) async {
    _endFade();
    _judge();
    final before = _now, player = _spare;
    final ready = url == _next && at == Duration.zero;
    _next = null;
    _url = url;
    _ok = false;
    _active = 1 - _active;
    if (ready && fade != null) {
      if (fade > Duration.zero) _blend(before, player, fade);
    } else {
      unawaited(before.pause());
    }
    if (!ready) {
      if (player.playing) await player.pause();
      await _set(player, url, at);
    }
    if (player == _now) _ok = true;
  }

  void play() => unawaited(_now.play());

  void pause() {
    _endFade();
    unawaited(_now.pause());
  }

  Future<void> seek(Duration to) {
    _endFade();
    _sinceSeek.reset();
    _stall = null;
    return _now.seek(to);
  }

  Future<void> stop() async {
    _endFade();
    _next = null;
    _ok = false;
    for (final player in _players) {
      await player.stop();
    }
  }

  /// The size that songs load in now, counted from the best.
  int get _size => max(_step, _bitrates.indexOf(quality));

  Future<void> _set(AudioPlayer player, Uri url, Duration at) =>
      player.setAudioSource(AudioSource.uri(_size == 0 ? url : atBitrate(url, _bitrates[_size])), initialPosition: at);

  void _onState(AudioPlayer player, ProcessingState state) {
    if (player != _now) {
      // It ran out under the next song. Left playing, it would start by itself once it gets a new one.
      if (state == ProcessingState.completed) unawaited(player.pause());
      return;
    }
    if (_ok && state == ProcessingState.completed) return onEnd();
    final midSong = _ok && player.playing && player.position > _second && _sinceSeek.elapsed > _second;
    if (state == ProcessingState.buffering && midSong) {
      _stall = Stopwatch()..start();
    } else if (state == ProcessingState.ready) {
      final stalled = _stall != null && _stall!.elapsed >= _second;
      _stall = null;
      if (stalled) {
        _troubled = true;
        if (++_stalls == 2) unawaited(_smaller());
      }
    }
    onChange();
  }

  void _onError(AudioPlayer player) {
    if (player != _now) {
      _next = null;
    } else if (_ok) {
      // Errors while it loads come out of load() instead.
      _ok = false;
      onBreak();
    }
  }

  /// Goes on from the same spot in a smaller file.
  Future<void> _smaller() async {
    _stalls = 0;
    if (_size == _bitrates.length - 1 || _url!.isScheme('file')) return;
    _step = _size + 1;
    final player = _now;
    _ok = false;
    try {
      await _set(player, _url!, player.position);
      if (player == _now) _ok = true;
    } on PlayerInterruptedException {
      // Another song was picked meanwhile.
    } on Exception {
      if (player == _now) onBreak();
    }
  }

  void _judge() {
    _smooth = _troubled || _step == 0 ? 0 : _smooth + 1;
    if (_smooth == 3) {
      _step--;
      _smooth = 0;
    }
    _troubled = false;
    _stalls = 0;
    _stall = null;
  }

  void _blend(AudioPlayer from, AudioPlayer to, Duration length) {
    final clock = Stopwatch()..start();
    void step() {
      final t = min(1.0, clock.elapsedMilliseconds / length.inMilliseconds);
      // Sine and cosine: together they stay equally loud.
      unawaited(to.setVolume(sin(t * pi / 2)));
      unawaited(from.setVolume(cos(t * pi / 2)));
      if (t == 1) _endFade();
    }

    step();
    _fade = Timer.periodic(const Duration(milliseconds: 50), (_) => step());
  }

  void _endFade() {
    if (_fade == null) return;
    _fade!.cancel();
    _fade = null;
    unawaited(_now.setVolume(1));
    final before = _spare;
    unawaited(before.pause().then((_) => before.setVolume(1)));
  }
}
