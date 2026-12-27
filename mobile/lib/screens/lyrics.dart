import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../app.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets/basics.dart';

/// The words of a song. Most know when each line is sung: that one lights up, and a tap on a line jumps there.
class Lyrics extends ConsumerStatefulWidget {
  const Lyrics(this.track, {super.key});
  final Track track;

  @override
  ConsumerState<Lyrics> createState() => _LyricsState();
}

class _LyricsState extends ConsumerState<Lyrics> {
  static const _original = 'Original', _latin = 'Latin script', _meaning = 'Meaning';

  /// Letters outside Latin: Devanagari, Tamil, Telugu, Gurmukhi…
  static final _foreign = RegExp(r'[^\p{Script=Latin}\p{N}\p{P}\p{S}\s]', unicode: true);

  /// Someone who reads meanings wants them for the next song too.
  static String _chosen = _original;

  final _scroll = ScrollController();

  /// The song, the mode and how many lines are translated: with another look, the lines are in other places.
  (String, String, int)? _look;
  List<GlobalKey> _keys = [];

  /// When each line is sung, in seconds. Empty when nobody knows.
  List<num> _times = [];
  int _at = -1;

  /// When you last scrolled yourself.
  DateTime _touched = DateTime(0);

  @override
  void initState() {
    super.initState();
    player.position.addListener(_follow);
  }

  @override
  void dispose() {
    player.position.removeListener(_follow);
    _scroll.dispose();
    super.dispose();
  }

  /// A line lights up a little early, or it would trail behind the singer.
  int _now() => _times.lastIndexWhere((time) => time <= player.position.value.inMilliseconds / 1000 + .3);

  void _follow() {
    if (_now() == _at) return;
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) => _centre());
  }

  void _centre() {
    final line = _at < 0 ? null : _keys[_at].currentContext?.findRenderObject();
    if (line == null || DateTime.now().difference(_touched) < const Duration(seconds: 4)) return;
    final to = RenderAbstractViewport.of(line).getOffsetToReveal(line, .5).offset;
    final spot = to.clamp(0.0, _scroll.position.maxScrollExtent);
    MediaQuery.disableAnimationsOf(context)
        ? _scroll.jumpTo(spot)
        : _scroll.animateTo(spot, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
  }

  @override
  Widget build(BuildContext context) {
    final path = '/music/tracks/${Uri.encodeComponent(widget.track.id)}/lyrics';
    final answer = ref.watch(remote(path));
    if (answer.hasValue) return _words(answer.value as Json?, path);
    if (answer.isLoading) {
      return const Pulse(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 14,
          children: [Bone(width: 260, height: 22), Bone(width: 200, height: 22), Bone(width: 240, height: 22)],
        ),
      );
    }
    return Center(
      child: Tap(
        onTap: () => ref.invalidate(remote(path)),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Text('Couldn’t load the lyrics. Tap to try again.', style: text(14, color: neutral300)),
        ),
      ),
    );
  }

  Widget _words(Json? lyrics, String path) {
    final lines = jsonList(lyrics?['lines']), synced = lyrics?['synced'] == true;
    _times = [
      if (synced)
        for (final line in lines) line['time'] as num? ?? double.infinity,
    ];
    _at = _now();
    if (lines.isEmpty) {
      return Center(
        child: Text(
          lyrics?['instrumental'] == true
              ? 'This one is instrumental. Enjoy the music.'
              : 'No lyrics for this song yet.',
          style: text(14, color: neutral400),
        ),
      );
    }
    final modes = [_original, if (lines.any((l) => _foreign.hasMatch('${l['text']}'))) _latin, _meaning];
    final mode = modes.contains(_chosen) ? _chosen : _original, translated = mode != _original && api.loggedIn;
    final answer = translated ? ref.watch(remote('$path/translation')) : null;
    final other = jsonList((answer?.value as Json?)?['lines']);
    String of(int i, String what) => '${other.elementAtOrNull(i)?[what] ?? ''}'.trim();

    final look = (path, mode, other.length);
    if (_look != look) {
      final anew = _look?.$1 != path;
      _look = look;
      if (anew) {
        _keys = [for (final _ in lines) GlobalKey()];
        _touched = DateTime(0);
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (anew) _scroll.jumpTo(0);
        _centre();
      });
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            spacing: 6,
            children: [
              for (final name in modes) Choice(name, chosen: name == mode, onTap: () => setState(() => _chosen = name)),
            ],
          ),
        ),
        if (mode != _original)
          Padding(padding: const EdgeInsets.only(top: 8), child: _note(answer, mode, '$path/translation')),
        const SizedBox(height: 12),
        Expanded(
          child: NotificationListener<ScrollUpdateNotification>(
            onNotification: (move) {
              if (move.dragDetails != null) _touched = DateTime.now();
              return true;
            },
            child: SingleChildScrollView(
              controller: _scroll,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (i, line) in lines.indexed)
                    _line(
                      i,
                      [
                        mode == _latin ? of(i, 'latin') : '',
                        '${line['text'] ?? ''}',
                      ].firstWhere((words) => words.isNotEmpty, orElse: () => synced ? '♪' : ''),
                      // Not under a line that is English already.
                      mode == _meaning && of(i, 'meaning').toLowerCase() != '${line['text']}'.trim().toLowerCase()
                          ? of(i, 'meaning')
                          : '',
                    ),
                  if (!synced)
                    Padding(
                      padding: const EdgeInsets.only(top: 20),
                      child: Text('These lyrics aren’t synced to the song.', style: text(12, color: neutral500)),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _line(int i, String words, String meaning) {
    final synced = _times.isNotEmpty;
    final color = !synced
        ? const Color(0xd9ffffff)
        : i == _at
        ? Colors.white
        : Colors.white.withValues(alpha: i < _at ? .45 : .6);
    final line = Padding(
      key: _keys[i],
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            words,
            style: text(20, weight: FontWeight.w700, color: color, height: 1.3),
          ),
          if (meaning.isNotEmpty) Text(meaning, style: text(14, color: const Color(0x99ffffff))),
        ],
      ),
    );
    if (!synced || _times[i].isInfinite) return line;
    return Tap(
      selected: i == _at,
      onTap: () {
        _touched = DateTime(0);
        player.seek(Duration(milliseconds: (_times[i] * 1000).round()));
      },
      child: line,
    );
  }

  Widget _note(AsyncValue<Object?>? answer, String mode, String path) {
    if (answer == null) {
      return Tap(
        onTap: askToLogIn,
        child: Text('Log in to see the lyrics in Latin script and in English.', style: text(12, color: neutral300)),
      );
    }
    if (answer.hasError && !answer.isLoading) {
      final error = answer.error, busy = error is ApiError && error.status == 503;
      return Tap(
        onTap: () => ref.invalidate(remote(path)),
        child: Text(
          '${busy
              ? 'The translator is busy.'
              : error is ApiError && error.status == 429
              ? error.message
              : "Couldn't translate these lyrics."} Tap to try again.',
          style: text(12, color: warning300),
        ),
      );
    }
    return Semantics(
      liveRegion: true,
      child: Text(
        answer.hasValue ? 'By AI, line by line' : 'Translating… (the first time for this song takes a few seconds)',
        style: text(12, color: neutral400),
      ),
    );
  }
}
