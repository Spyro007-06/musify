import 'dart:ui';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart' hide RepeatMode;

import '../app.dart';
import '../models.dart';
import '../play_queue.dart';
import '../theme.dart';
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
        return Scaffold(
          backgroundColor: neutral950,
          body: Stack(
            fit: StackFit.expand,
            children: [
              _Glow(track.artwork),
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: Column(
                    children: [
                      _Header(track, lyrics: _lyrics, onLyrics: () => setState(() => _lyrics = !_lyrics)),
                      Expanded(
                        // Small screens and large letters: scroll rather than cut off.
                        child: LayoutBuilder(
                          builder: (context, space) => SingleChildScrollView(
                            child: ConstrainedBox(
                              constraints: BoxConstraints(minHeight: space.maxHeight),
                              child: Center(
                                child: SizedBox(
                                  width: 512,
                                  child: _Body(track, height: space.maxHeight, lyrics: _lyrics),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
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

/// The cover's colours behind everything.
class _Glow extends StatelessWidget {
  const _Glow(this.artwork);
  final String? artwork;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: Stack(
      fit: StackFit.expand,
      children: [
        Positioned(
          top: -160,
          left: -100,
          right: -100,
          height: 560,
          child: Opacity(
            opacity: .3,
            child: ImageFiltered(
              imageFilter: ImageFilter.blur(sigmaX: 60, sigmaY: 60, tileMode: TileMode.decal),
              // Blurred beyond recognition, so a small picture will do.
              child: FittedBox(child: Cover(artwork, size: 50, round: true)),
            ),
          ),
        ),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0x6615211b), Color(0xcc101916), Colors.black],
            ),
          ),
        ),
      ],
    ),
  );
}

class _Header extends StatelessWidget {
  const _Header(this.track, {required this.lyrics, required this.onLyrics});
  final Track track;
  final bool lyrics;
  final VoidCallback onLyrics;

  @override
  Widget build(BuildContext context) {
    final album = track.album?.title ?? '';
    final source = player.queue.source ?? '';
    return Row(
      children: [
        IconTap(
          LucideIcons.chevronDown,
          label: 'Minimize player',
          size: 24,
          color: neutral300,
          onTap: () => router.pop(),
        ),
        // As wide as the buttons on the other side, so the words are in the middle.
        const SizedBox(width: 44),
        Expanded(
          child: Column(
            children: [
              Text(
                source.isNotEmpty
                    ? 'PLAYING FROM'
                    : album.isNotEmpty
                    ? 'PLAYING FROM ALBUM'
                    : 'NOW PLAYING',
                style: text(10, weight: FontWeight.w600, color: neutral400).copyWith(letterSpacing: 1),
              ),
              Text(
                [source, album, track.title].firstWhere((s) => s.isNotEmpty, orElse: () => ''),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text(12, weight: FontWeight.w500),
              ),
            ],
          ),
        ),
        IconTap(
          LucideIcons.micVocal,
          label: lyrics ? 'Show artwork' : 'Show lyrics',
          selected: lyrics,
          color: lyrics ? brand400 : neutral300,
          onTap: onLyrics,
        ),
        IconTap(LucideIcons.listMusic, label: 'Queue', color: neutral300, onTap: () => open('/queue')),
      ],
    );
  }
}

class _Body extends StatelessWidget {
  const _Body(this.track, {required this.height, required this.lyrics});
  final Track track;
  final double height;
  final bool lyrics;

  @override
  Widget build(BuildContext context) {
    final queue = player.queue;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 16),
        // As big as fits with everything below it.
        if (lyrics)
          SizedBox(height: (height - 270).clamp(220, 640), child: Lyrics(track))
        else
          Swipe(
            onLeft: player.next,
            onRight: () => player.previous(restart: false),
            child: Center(
              heightFactor: 1,
              child: Container(
                constraints: BoxConstraints(maxWidth: (height - 270).clamp(140, 420)),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0x1affffff)),
                  boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 40, offset: Offset(0, 16))],
                ),
                child: AspectRatio(
                  aspectRatio: 1,
                  child: FittedBox(child: Cover(track.artwork, size: 400, radius: 16, icon: LucideIcons.disc3)),
                ),
              ),
            ),
          ),
        const SizedBox(height: 28),
        Padding(
          padding: const EdgeInsets.only(left: 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: display(20)),
                    Text(
                      player.error ?? track.artistNames,
                      maxLines: player.error == null ? 1 : 2,
                      overflow: TextOverflow.ellipsis,
                      style: text(14, color: player.error == null ? neutral400 : warning300),
                    ),
                  ],
                ),
              ),
              IconTap(LucideIcons.listPlus, label: 'Add to playlist', onTap: () => addToPlaylist(context, track)),
              ListenableBuilder(
                listenable: downloads,
                builder: (context, _) => Tap(
                  label: downloads.has(track.id) ? 'Download (saved in Musify)' : 'Download',
                  onTap: () => showDownloadChoice(context, track),
                  child: SizedBox.square(dimension: 44, child: Center(child: DownloadIcon(track))),
                ),
              ),
              Heart(track, size: 24),
            ],
          ),
        ),
        const SizedBox(height: 8),
        const SeekBar(),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            IconTap(
              LucideIcons.shuffle,
              label: 'Shuffle',
              selected: queue.shuffle,
              color: queue.shuffle ? brand400 : neutral400,
              onTap: () => player.edit((q) => q.toggleShuffle()),
            ),
            IconTap(
              Icons.skip_previous_rounded,
              label: 'Previous track',
              size: 34,
              area: 52,
              color: Colors.white,
              buzz: true,
              onTap: player.previous,
            ),
            PlayDisc(playing: player.playing, busy: player.waiting, size: 64, fill: brand400, onTap: player.toggle),
            IconTap(
              Icons.skip_next_rounded,
              label: 'Next track',
              size: 34,
              area: 52,
              color: Colors.white,
              buzz: true,
              onTap: player.next,
            ),
            IconTap(
              queue.repeat == RepeatMode.one ? LucideIcons.repeat1 : LucideIcons.repeat,
              label: 'Repeat: ${queue.repeat.name}',
              selected: queue.repeat != RepeatMode.off,
              color: queue.repeat == RepeatMode.off ? neutral400 : brand400,
              onTap: () => player.edit((q) => q.cycleRepeat()),
            ),
          ],
        ),
        const SizedBox(height: 16),
      ],
    );
  }
}

/// Where the song is. Dragging only moves it once you let go.
class SeekBar extends StatefulWidget {
  const SeekBar({super.key});

  @override
  State<SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<SeekBar> {
  double? _dragged;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: player.position,
    builder: (context, position, _) {
      final all = player.duration.inMilliseconds.toDouble();
      final now = (_dragged ?? position.inMilliseconds.toDouble()).clamp(0.0, all);
      String time(double ms) => formatDuration(Duration(milliseconds: ms.round()));
      return Column(
        children: [
          SliderTheme(
            data: SliderThemeData(
              trackHeight: 4,
              activeTrackColor: brand400,
              inactiveTrackColor: neutral700,
              thumbColor: Colors.white,
              overlayColor: brand400.withValues(alpha: .15),
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 18),
              trackShape: const RoundedRectSliderTrackShape(),
            ),
            child: Semantics(
              label: 'Song position',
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
          ExcludeSemantics(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (final ms in [now, all])
                    Text(
                      time(ms),
                      style: text(12, color: neutral400).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                    ),
                ],
              ),
            ),
          ),
        ],
      );
    },
  );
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
