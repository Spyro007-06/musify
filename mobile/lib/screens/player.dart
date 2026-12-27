import 'dart:math';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart' hide RepeatMode;

import '../app.dart';
import '../models.dart';
import '../play_queue.dart';
import '../theme.dart';
import '../tint.dart';
import '../widgets/basics.dart';
import '../widgets/media.dart';
import '../widgets/playlists.dart';
import '../widgets/swipe.dart';
import 'lyrics.dart';

/// The song that plays, over the whole screen.
class PlayerScreen extends StatefulWidget {
  const PlayerScreen({super.key});

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  /// The lyrics instead of the cover. Stays that way until you switch back.
  static bool _lyrics = false;

  @override
  Widget build(BuildContext context) => PullDown(
    child: ListenableBuilder(
      listenable: player,
      builder: (context, _) {
        final track = player.current;
        if (track == null) return const _Gone();
        return Tinted(
          track.artwork,
          builder: (context, tint) => Scaffold(
            backgroundColor: tint.deep,
            body: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [tint.back, tint.back, tint.deep],
                  stops: const [0, .55, 1],
                ),
              ),
              child: Stack(
                children: [
                  // Small screens and large letters: scroll rather than cut off.
                  LayoutBuilder(
                    builder: (context, space) => SingleChildScrollView(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minHeight: space.maxHeight),
                        child: SizedBox(
                          width: space.maxWidth,
                          child: _Body(track, tint, space: space.biggest, lyrics: _lyrics),
                        ),
                      ),
                    ),
                  ),
                  _Header(track, tint, lyrics: _lyrics, onLyrics: () => setState(() => _lyrics = !_lyrics)),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}

/// Closes a screen that has nothing left to show, after a logout for example.
class _Gone extends StatefulWidget {
  const _Gone();

  @override
  State<_Gone> createState() => _GoneState();
}

class _GoneState extends State<_Gone> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && router.canPop()) router.pop();
    });
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// Words and icons that aren't the main thing, on any [Tint].
const _quiet = Color(0xc7ffffff);

class _Header extends StatelessWidget {
  const _Header(this.track, this.tint, {required this.lyrics, required this.onLyrics});
  final Track track;
  final Tint tint;
  final bool lyrics;
  final VoidCallback onLyrics;

  @override
  Widget build(BuildContext context) {
    final album = track.album?.title ?? '';
    final source = player.queue.source ?? '';
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
        child: Row(
          children: [
            IconTap(
              LucideIcons.chevronDown,
              label: 'Minimize player',
              size: 26,
              area: 48,
              color: Colors.white,
              onTap: () => router.pop(),
            ),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    source.isNotEmpty
                        ? 'PLAYING FROM'
                        : album.isNotEmpty
                        ? 'PLAYING FROM ALBUM'
                        : 'NOW PLAYING',
                    style: text(10, weight: FontWeight.w600, color: _quiet).copyWith(letterSpacing: 1),
                  ),
                  Text(
                    [source, album, track.title].firstWhere((s) => s.isNotEmpty, orElse: () => ''),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text(13, weight: FontWeight.w600),
                  ),
                ],
              ),
            ),
            IconTap(
              LucideIcons.micVocal,
              label: lyrics ? 'Show artwork' : 'Show lyrics',
              selected: lyrics,
              area: 48,
              color: lyrics ? tint.accent : Colors.white,
              onTap: onLyrics,
            ),
          ],
        ),
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body(this.track, this.tint, {required this.space, required this.lyrics});
  final Track track;
  final Tint tint;
  final Size space;
  final bool lyrics;

  /// What everything below the cover needs at least, with letters of the usual size.
  static const _controls = 288.0;

  @override
  Widget build(BuildContext context) {
    final edge = MediaQuery.paddingOf(context), left = space.height - _controls - edge.bottom;
    // On a phone held upright the cover goes from edge to edge. Elsewhere it's a card in the middle.
    final whole = space.width <= left * 1.25, roomy = !lyrics && left - space.width > 124;
    return Column(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        if (lyrics)
          Padding(
            padding: EdgeInsets.fromLTRB(24, edge.top + 64, 24, 0),
            child: SizedBox(
              width: 512,
              height: (left - edge.top - 64).clamp(220, double.infinity),
              child: Lyrics(track),
            ),
          )
        else if (whole)
          Padding(
            // With room to spare it starts lower, so the words above don't lie on it.
            padding: EdgeInsets.only(top: roomy ? edge.top + 24 : 0),
            child: SizedBox(
              width: space.width,
              height: min(space.width, left),
              child: _Covers(track, bothEnds: roomy),
            ),
          )
        else
          Padding(
            padding: EdgeInsets.only(top: edge.top + 64),
            child: Swipe(
              onLeft: player.next,
              onRight: () => player.previous(restart: false),
              child: SizedBox.square(dimension: (left - edge.top - 64).clamp(140, 460), child: _picture(track, 16)),
            ),
          ),
        SizedBox(
          width: 560,
          child: Padding(
            padding: EdgeInsets.fromLTRB(24, 12, 24, edge.bottom + 16),
            child: _Controls(track, tint, roomy: roomy),
          ),
        ),
      ],
    );
  }
}

Widget _picture(Track track, double radius) => ClipRRect(
  borderRadius: BorderRadius.circular(radius),
  child: FittedBox(
    fit: BoxFit.cover,
    child: Cover(track.artwork, size: 400, radius: 0, icon: LucideIcons.disc3),
  ),
);

/// The cover from edge to edge, with the songs before and after at its sides. It melts into the colour below.
class _Covers extends StatelessWidget {
  const _Covers(this.track, {required this.bothEnds});
  final Track track;

  /// Into the colour above it too. Otherwise it reaches the top of the screen, and is shaded there for the words on it.
  final bool bothEnds;

  @override
  Widget build(BuildContext context) {
    final queue = player.queue;
    // Two with the same key would be one too many.
    final seen = {track.id};
    Widget? page(Track? song) => song == null || !seen.add(song.id) ? null : _page(song);
    return ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (area) => LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          bothEnds ? const Color(0x00ffffff) : const Color(0x40ffffff),
          if (!bothEnds) const Color(0x40ffffff),
          Colors.white,
          Colors.white,
          const Color(0xbfffffff),
          const Color(0x40ffffff),
          const Color(0x00ffffff),
        ],
        stops: [0, if (!bothEnds) .26, bothEnds ? .16 : .46, .62, .78, .91, 1],
      ).createShader(area),
      child: AnimatedOpacity(
        opacity: player.playing ? 1 : .6,
        duration: const Duration(milliseconds: 300),
        child: Swipe(
          onLeft: player.next,
          onRight: () => player.previous(restart: false),
          after: queue.repeat == RepeatMode.one ? null : page(queue.next),
          before: page(queue.previous),
          child: _page(track),
        ),
      ),
    );
  }

  Widget _page(Track song) => SizedBox.expand(key: ValueKey(song.id), child: _picture(song, 0));
}

class _Controls extends StatelessWidget {
  const _Controls(this.track, this.tint, {required this.roomy});
  final Track track;
  final Tint tint;

  /// A tall screen: more air, and a title may take two lines.
  final bool roomy;

  @override
  Widget build(BuildContext context) {
    final queue = player.queue, gap = SizedBox(height: roomy ? 26 : 8);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  Text(
                    track.title,
                    maxLines: roomy ? 2 : 1,
                    overflow: TextOverflow.ellipsis,
                    style: display(roomy ? 28 : 24, height: 1.15),
                  ),
                  Text(
                    player.error ?? track.artistNames,
                    maxLines: player.error == null ? 1 : 2,
                    overflow: TextOverflow.ellipsis,
                    style: text(15, color: player.error == null ? _quiet : warning300),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Heart(track, size: 28, area: 48, color: Colors.white, liked: tint.accent),
          ],
        ),
        gap,
        SeekBar(color: tint.accent, moving: player.playing && !player.waiting),
        gap,
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            IconTap(
              LucideIcons.shuffle,
              label: 'Shuffle',
              selected: queue.shuffle,
              area: 48,
              color: queue.shuffle ? tint.accent : _quiet,
              onTap: () => player.edit((q) => q.toggleShuffle()),
            ),
            IconTap(
              Icons.skip_previous_rounded,
              label: 'Previous track',
              size: 40,
              area: 52,
              color: Colors.white,
              buzz: true,
              onTap: player.previous,
            ),
            _Play(tint.accent),
            IconTap(
              Icons.skip_next_rounded,
              label: 'Next track',
              size: 40,
              area: 52,
              color: Colors.white,
              buzz: true,
              onTap: player.next,
            ),
            IconTap(
              queue.repeat == RepeatMode.one ? LucideIcons.repeat1 : LucideIcons.repeat,
              label: 'Repeat: ${queue.repeat.name}',
              selected: queue.repeat != RepeatMode.off,
              area: 48,
              color: queue.repeat == RepeatMode.off ? _quiet : tint.accent,
              onTap: () => player.edit((q) => q.cycleRepeat()),
            ),
          ],
        ),
        gap,
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            IconTap(
              LucideIcons.listPlus,
              label: 'Add to playlist',
              area: 48,
              color: _quiet,
              onTap: () => addToPlaylist(context, track),
            ),
            ListenableBuilder(
              listenable: downloads,
              builder: (context, _) => Tap(
                label: downloads.has(track.id) ? 'Download (saved in Musify)' : 'Download',
                onTap: () => showDownloadChoice(context, track),
                child: SizedBox.square(
                  dimension: 48,
                  child: Center(
                    child: DownloadIcon(track, color: _quiet, saved: tint.accent),
                  ),
                ),
              ),
            ),
            IconTap(LucideIcons.listMusic, label: 'Queue', area: 48, color: _quiet, onTap: () => open('/queue')),
          ],
        ),
      ],
    );
  }
}

/// The play button: a circle at rest, squarer while the music plays.
class _Play extends StatelessWidget {
  const _Play(this.color);
  final Color color;

  @override
  Widget build(BuildContext context) {
    final playing = player.playing, still = MediaQuery.disableAnimationsOf(context);
    final time = still ? Duration.zero : const Duration(milliseconds: 280);
    return Tap(
      label: playing ? 'Pause' : 'Play',
      buzz: true,
      onTap: player.toggle,
      child: AnimatedContainer(
        duration: time,
        curve: Curves.easeOutCubic,
        width: 72,
        height: 72,
        decoration: ShapeDecoration(
          color: color,
          shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(playing ? 25 : 36)),
        ),
        child: Center(
          child: player.waiting
              ? const Spinner(size: 32, color: Colors.black)
              : AnimatedSwitcher(
                  duration: time,
                  transitionBuilder: (child, shown) => FadeTransition(
                    opacity: shown,
                    child: ScaleTransition(scale: shown, child: child),
                  ),
                  child: Icon(
                    playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                    key: ValueKey(playing),
                    size: 44,
                    color: Colors.black,
                  ),
                ),
        ),
      ),
    );
  }
}

/// Where the song is, as a wave that moves while the music does. Dragging only moves the song once you let go.
class SeekBar extends StatefulWidget {
  const SeekBar({super.key, required this.color, required this.moving});
  final Color color;
  final bool moving;

  @override
  State<SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<SeekBar> with TickerProviderStateMixin {
  late final _drift = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800));
  late final _swell = AnimationController(vsync: this, duration: const Duration(milliseconds: 400))
    ..addStatusListener((status) {
      if (status.isDismissed) _drift.stop();
    });
  double? _dragged;

  @override
  void dispose() {
    _drift.dispose();
    _swell.dispose();
    super.dispose();
  }

  /// Flat while the music rests, while you drag, and while another page lies on top.
  void _waveOrRest() {
    final wave =
        widget.moving &&
        _dragged == null &&
        !MediaQuery.disableAnimationsOf(context) &&
        (ModalRoute.isCurrentOf(context) ?? true);
    if (!wave) {
      _swell.reverse();
    } else if (!_swell.isForwardOrCompleted) {
      _drift.repeat();
      _swell.forward();
    }
  }

  @override
  Widget build(BuildContext context) {
    _waveOrRest();
    return ValueListenableBuilder(
      valueListenable: player.position,
      builder: (context, position, _) {
        final all = player.duration.inMilliseconds.toDouble();
        final now = (_dragged ?? position.inMilliseconds.toDouble()).clamp(0.0, all);
        String time(double ms) => formatDuration(Duration(milliseconds: ms.round()));
        return Column(
          children: [
            Stack(
              children: [
                Positioned.fill(
                  child: RepaintBoundary(
                    child: CustomPaint(painter: _Wave(_drift, _swell, all == 0 ? 0 : now / all, widget.color)),
                  ),
                ),
                // Takes the finger and speaks to TalkBack. The wave is its look.
                SliderTheme(
                  data: SliderThemeData(
                    padding: EdgeInsets.zero,
                    trackHeight: 4,
                    activeTrackColor: Colors.transparent,
                    inactiveTrackColor: Colors.transparent,
                    disabledActiveTrackColor: Colors.transparent,
                    disabledInactiveTrackColor: Colors.transparent,
                    overlayColor: Colors.transparent,
                    thumbShape: SliderComponentShape.noThumb,
                    trackShape: const RoundedRectSliderTrackShape(),
                  ),
                  child: Semantics(
                    label: 'Song position',
                    child: SizedBox(
                      height: 48,
                      child: Slider(
                        value: all == 0 ? 0 : now,
                        max: all == 0 ? 1 : all,
                        semanticFormatterCallback: (value) => '${time(value)} of ${time(all)}',
                        onChanged: all == 0 ? null : (value) => setState(() => _dragged = value),
                        onChangeEnd: (value) {
                          player.seek(Duration(milliseconds: value.round()));
                          setState(() => _dragged = null);
                        },
                      ),
                    ),
                  ),
                ),
              ],
            ),
            ExcludeSemantics(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (final ms in [now, all])
                    Text(
                      time(ms),
                      style: text(12, color: _quiet).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _Wave extends CustomPainter {
  _Wave(this.drift, this.swell, this.part, this.color) : super(repaint: Listenable.merge([drift, swell]));
  final Animation<double> drift, swell;
  final double part;
  final Color color;

  static const _length = 34.0, _height = 4.0;

  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.height / 2, at = size.width * part;
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 4;
    canvas.drawLine(Offset(at, middle), Offset(size.width, middle), line..color = const Color(0x3dffffff));
    double up(double x) => middle + sin((x / _length - drift.value) * 2 * pi) * _height * swell.value;
    final wave = Path()..moveTo(0, up(0));
    for (var x = 2.0; x < at; x += 2) {
      wave.lineTo(x, up(x));
    }
    canvas
      ..drawPath(wave..lineTo(at, up(at)), line..color = color)
      ..drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(at, middle), width: 5, height: 22),
          const Radius.circular(3),
        ),
        Paint()..color = Colors.white,
      );
  }

  @override
  bool shouldRepaint(_Wave old) => old.part != part || old.color != color;
}

/// Closes a screen that came from below when you pull it down again.
class PullDown extends StatefulWidget {
  const PullDown({super.key, required this.child});
  final Widget child;

  @override
  State<PullDown> createState() => _PullDownState();
}

class _PullDownState extends State<PullDown> {
  double _pulled = 0;
  bool _held = false;

  void _release(double speed) {
    if (_pulled > 120 || speed > 700 && _pulled > 0) return router.pop();
    setState(() {
      _pulled = 0;
      _held = false;
    });
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    onVerticalDragStart: (_) => _held = true,
    onVerticalDragUpdate: (drag) => setState(() => _pulled = (_pulled + drag.delta.dy).clamp(0, double.infinity)),
    onVerticalDragEnd: (drag) => _release(drag.primaryVelocity ?? 0),
    onVerticalDragCancel: () => _release(0),
    child: AnimatedContainer(
      duration: _held ? Duration.zero : const Duration(milliseconds: 200),
      curve: Curves.easeOut,
      transform: Matrix4.translationValues(0, _pulled, 0),
      child: widget.child,
    ),
  );
}
