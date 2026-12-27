import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../app.dart';
import '../models.dart';
import '../theme.dart';
import 'basics.dart';
import 'playlists.dart';
import 'swipe.dart';

/// Taps on the song that plays pause it, on any other they start it.
void playOrPause(Track track, void Function(Track track) start) {
  buzz();
  player.current?.id == track.id ? player.toggle() : start(track);
}

/// One song in a list.
class SongRow extends StatelessWidget {
  const SongRow(this.track, {super.key, this.index, required this.onPlay, this.onRemove});

  final Track track;

  /// Its place in the list, if that matters.
  final int? index;
  final void Function(Track track) onPlay;

  /// Takes the song out of a playlist of yours.
  final void Function(Track track)? onRemove;

  void _menu(BuildContext context) =>
      showSongMenu(context, track, onRemove: onRemove == null ? null : () => onRemove!(track));

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: player,
    builder: (context, _) {
      final current = player.current?.id == track.id, playing = current && player.playing;
      return Swipe(
        onRight: () => addToQueue(track),
        behind: Container(
          padding: const EdgeInsets.only(left: 24),
          alignment: Alignment.centerLeft,
          decoration: BoxDecoration(color: brand500, borderRadius: BorderRadius.circular(12)),
          child: const Icon(LucideIcons.listEnd, size: 22, color: Colors.black),
        ),
        child: Container(
          decoration: BoxDecoration(
            color: current ? const Color(0x14ffffff) : null,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: current ? brand500.withValues(alpha: .2) : Colors.transparent),
          ),
          child: Row(
            children: [
              Expanded(
                child: Tap(
                  label: '${playing ? 'Pause' : 'Play'} ${track.title}, ${track.artistNames}',
                  selected: current,
                  onTap: () => playOrPause(track, onPlay),
                  onLongPress: () => _menu(context),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                    child: Row(
                      children: [
                        if (index != null)
                          Container(
                            constraints: const BoxConstraints(minWidth: 20),
                            margin: const EdgeInsets.only(right: 12),
                            alignment: Alignment.center,
                            child: playing
                                ? const Icon(LucideIcons.volume2, size: 16, color: brand400)
                                : Text('${index! + 1}', style: text(12, color: neutral400)),
                          ),
                        Cover(track.artwork, size: 40),
                        const SizedBox(width: 12),
                        Expanded(child: SongTitle(track, current: current)),
                      ],
                    ),
                  ),
                ),
              ),
              IconTap(
                LucideIcons.ellipsisVertical,
                label: 'More options for ${track.title}',
                size: 16,
                area: 40,
                onTap: () => _menu(context),
              ),
              Heart(track, size: 18, area: 40),
            ],
          ),
        ),
      );
    },
  );
}

class SongTitle extends StatelessWidget {
  const SongTitle(this.track, {super.key, this.current = false, this.size = 14, this.note});
  final Track track;
  final bool current;
  final double size;

  /// Shown in place of the artists.
  final String? note;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Row(
        children: [
          Flexible(
            child: Text(
              track.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: text(size, weight: FontWeight.w500, color: current ? brand400 : Colors.white),
            ),
          ),
          if (track.isExplicit)
            Container(
              margin: const EdgeInsets.only(left: 6),
              padding: const EdgeInsets.symmetric(horizontal: 4),
              decoration: BoxDecoration(color: neutral700, borderRadius: BorderRadius.circular(4)),
              child: Text(
                'E',
                style: text(9, weight: FontWeight.w700, color: neutral300),
              ),
            ),
        ],
      ),
      Text(
        note ?? track.artistNames,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: text(size - 2, color: note == null ? neutral400 : warning300),
      ),
    ],
  );
}

class Heart extends StatelessWidget {
  const Heart(this.track, {super.key, this.size = 20, this.area = 44, this.color = neutral400, this.liked = brand400});
  final Track track;
  final double size, area;
  final Color color, liked;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: likes,
    builder: (context, _) {
      final on = likes.has(track);
      return IconTap(
        on ? Icons.favorite_rounded : Icons.favorite_border_rounded,
        label: on ? 'Unlike' : 'Like',
        size: size,
        area: area,
        color: on ? liked : color,
        buzz: true,
        onTap: () => likes.toggle(track),
      );
    },
  );
}

/// A download arrow, a spinner while the song comes in, a tick once it's saved.
class DownloadIcon extends StatelessWidget {
  const DownloadIcon(this.track, {super.key, this.size = 20, this.color = neutral400, this.saved = brand400});
  final Track track;
  final double size;
  final Color color, saved;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: downloads,
    builder: (context, _) => downloads.isComing(track.id)
        ? Spinner(size: size, color: color)
        : downloads.has(track.id)
        ? Icon(LucideIcons.circleCheck, size: size, color: saved)
        : Icon(LucideIcons.download, size: size, color: color),
  );
}

void showSongMenu(BuildContext context, Track track, {VoidCallback? onRemove}) => showSheet<void>(context, [
  Padding(
    padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
    child: Row(
      children: [
        Cover(track.artwork, size: 44),
        const SizedBox(width: 12),
        Expanded(child: SongTitle(track)),
      ],
    ),
  ),
  const Divider(height: 1, color: neutral800),
  SheetRow(const Icon(LucideIcons.listEnd, size: 20, color: neutral400), 'Add to queue', () => addToQueue(track)),
  SheetRow(
    const Icon(LucideIcons.listPlus, size: 20, color: neutral400),
    'Add to playlist',
    () => addToPlaylist(context, track),
  ),
  SheetRow(DownloadIcon(track), 'Download', () => showDownloadChoice(context, track)),
  if (onRemove != null)
    SheetRow(
      const Icon(LucideIcons.trash2, size: 20, color: danger400),
      'Remove from playlist',
      onRemove,
      color: danger400,
    ),
]);

/// Where to save a song. Every Download button asks this.
void showDownloadChoice(BuildContext context, Track track) => showSheet<void>(context, [
  SheetHead(LucideIcons.download, 'Download', track.title),
  if (downloads.has(track.id))
    SheetRow(
      const Icon(LucideIcons.trash2, size: 20, color: brand400),
      'Remove from Musify',
      () => downloads.remove(track),
      detail: "It's saved in the app. Remove it to free up space on your phone.",
    )
  else
    SheetRow(
      DownloadIcon(track),
      'Save in Musify',
      () => downloads.isComing(track.id) ? null : downloads.save(track),
      detail:
          'Kept inside the app (Library → Downloads). Plays from your phone: no data used, no buffering on a '
          'weak connection.',
    ),
  SheetRow(
    const Icon(LucideIcons.smartphone, size: 20, color: brand400),
    'Save to this device',
    () => downloads.saveToDevice(track),
    detail: "Downloads the song file (.m4a) into your phone's Downloads folder, to keep or share.",
  ),
]);

/// What a sheet is about.
class SheetHead extends StatelessWidget {
  const SheetHead(this.icon, this.title, this.line, {super.key, this.color = brand400});
  final IconData icon;
  final String title;
  final String? line;
  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
    child: Row(
      children: [
        Icon(icon, size: 22, color: color),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(header: true, child: Text(title, style: display(18))),
              if (line != null)
                Text(
                  line!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: text(12, color: neutral400),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// A choice in a sheet. It closes the sheet, then does its thing.
class SheetRow extends StatelessWidget {
  const SheetRow(this.icon, this.title, this.onTap, {super.key, this.detail, this.color = neutral200});
  final Widget icon;
  final String title;
  final String? detail;
  final VoidCallback onTap;
  final Color color;

  @override
  Widget build(BuildContext context) => Tap(
    onTap: () {
      Navigator.pop(context);
      onTap();
    },
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      child: Row(
        crossAxisAlignment: detail == null ? CrossAxisAlignment.center : CrossAxisAlignment.start,
        children: [
          icon,
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: text(15, weight: FontWeight.w500, color: color),
                ),
                if (detail != null) Text(detail!, style: text(12, color: neutral400)),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

// ------ Cards ------

/// A cover with a title and a line under it: an album, an artist or a playlist.
class MediaCard extends StatelessWidget {
  const MediaCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.image,
    required this.onTap,
    this.onLongPress,
    this.icon = LucideIcons.music2,
    this.round = false,
    this.current = false,
    this.label,
    this.corners = const [],
  });

  MediaCard.album(Album album, {Key? key, VoidCallback? onTap})
    : this(
        key: key,
        title: album.title,
        subtitle: [?album.releaseYear, album.artist?.name ?? 'Various Artists'].join(' • '),
        image: album.artwork,
        icon: LucideIcons.disc3,
        onTap: onTap ?? () => open('/albums/${album.id}'),
      );

  MediaCard.artist(Artist artist, {Key? key, VoidCallback? onTap})
    : this(
        key: key,
        title: artist.name,
        subtitle: 'Artist',
        image: artist.image,
        icon: LucideIcons.user,
        round: true,
        onTap: onTap ?? () => open('/artists/${artist.id}'),
      );

  MediaCard.playlist(Playlist playlist, {Key? key, VoidCallback? onTap, List<Widget> corners = const []})
    : this(
        key: key,
        title: playlist.title,
        subtitle: (playlist.description ?? '').isEmpty ? 'By ${playlist.owner ?? 'MUSIFY'}' : playlist.description!,
        image: playlist.cover,
        icon: LucideIcons.listMusic,
        corners: corners,
        onTap: onTap ?? () => open(playlistPath(playlist.id)),
      );

  final String title, subtitle;
  final String? image, label;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final IconData icon;
  final bool round, current;

  /// Buttons on the cover, each placed by its own [Align].
  final List<Widget> corners;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Tap(
        label: label ?? '$title, $subtitle',
        onTap: onTap,
        onLongPress: onLongPress,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: neutral900.withValues(alpha: .4),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: current ? brand500.withValues(alpha: .3) : const Color(0x0dffffff)),
          ),
          child: Column(
            crossAxisAlignment: round ? CrossAxisAlignment.center : CrossAxisAlignment.start,
            children: [
              AspectRatio(
                aspectRatio: 1,
                child: FittedBox(
                  child: Cover(image, size: 160, radius: 8, round: round, icon: icon),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text(14, weight: FontWeight.w600, color: current ? brand400 : Colors.white),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text(12, color: neutral400),
              ),
            ],
          ),
        ),
      ),
      if (corners.isNotEmpty)
        Positioned(
          left: 12,
          right: 12,
          top: 12,
          child: AspectRatio(aspectRatio: 1, child: Stack(children: corners)),
        ),
    ],
  );
}

class SongCard extends StatelessWidget {
  const SongCard(this.track, {super.key, required this.onPlay});
  final Track track;
  final void Function(Track track) onPlay;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: player,
    builder: (context, _) {
      final current = player.current?.id == track.id, playing = current && player.playing;
      return MediaCard(
        title: track.title,
        subtitle: track.artistNames,
        image: track.artwork,
        current: current,
        label: '${playing ? 'Pause' : 'Play'} ${track.title}, ${track.artistNames}',
        onTap: () => playOrPause(track, onPlay),
        onLongPress: () => showSongMenu(context, track),
        corners: [
          Align(
            alignment: Alignment.topRight,
            child: IconTap(
              LucideIcons.listEnd,
              label: 'Add ${track.title} to queue',
              size: 18,
              color: Colors.white,
              fill: Colors.black54,
              area: 36,
              onTap: () => addToQueue(track),
            ),
          ),
          Align(
            alignment: Alignment.bottomRight,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: ExcludeSemantics(
                child: PlayDisc(playing: playing, onTap: () => playOrPause(track, onPlay)),
              ),
            ),
          ),
        ],
      );
    },
  );
}

/// The round play button.
class PlayDisc extends StatelessWidget {
  const PlayDisc({
    super.key,
    required this.playing,
    required this.onTap,
    this.label,
    this.size = 44,
    this.fill = brand500,
    this.color = Colors.black,
    this.busy = false,
  });

  final bool playing, busy;
  final VoidCallback? onTap;
  final String? label;
  final double size;
  final Color fill, color;

  @override
  Widget build(BuildContext context) => IconTap(
    playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
    label: label ?? (playing ? 'Pause' : 'Play'),
    size: size * .58,
    area: size,
    fill: fill,
    color: color,
    busy: busy,
    buzz: true,
    onTap: onTap,
  );
}

/// Plays a whole list, or pauses it when it's the one playing.
class PlayAll extends StatelessWidget {
  const PlayAll({
    super.key,
    required this.source,
    required this.tracks,
    required this.label,
    this.size = 56,
    this.fill = brand500,
    this.color = Colors.black,
  });
  final String source, label;
  final List<Track> tracks;
  final double size;
  final Color fill, color;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: player,
    builder: (context, _) {
      final playing = isPlayingFrom(source, tracks);
      return PlayDisc(
        playing: playing,
        label: playing ? 'Pause' : label,
        size: size,
        fill: fill,
        color: color,
        onTap: tracks.isEmpty ? null : () => playAll(source, tracks),
      );
    },
  );
}

bool _isFrom(String source, List<Track> tracks) =>
    player.queue.source == source && tracks.any((t) => t.id == player.current?.id);
bool isPlayingFrom(String source, List<Track> tracks) => player.playing && _isFrom(source, tracks);

void playAll(String source, List<Track> tracks) =>
    _isFrom(source, tracks) ? player.toggle() : player.playFrom(source, tracks.first, tracks);

/// A row of cards to swipe through.
class Shelf extends StatelessWidget {
  const Shelf({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    // To the edges of the screen, past the page's own margin.
    clipBehavior: Clip.none,
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 16,
      children: [for (final child in children) SizedBox(width: 150, child: child)],
    ),
  );
}

/// Two next to each other, each row as high as its content needs.
class Pairs extends StatelessWidget {
  const Pairs(this.children, {super.key, this.gap = 8});
  final List<Widget> children;
  final double gap;

  @override
  Widget build(BuildContext context) => Column(
    spacing: gap,
    children: [
      for (var i = 0; i < children.length; i += 2)
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: gap,
            children: [
              Expanded(child: children[i]),
              Expanded(child: i + 1 < children.length ? children[i + 1] : const SizedBox()),
            ],
          ),
        ),
    ],
  );
}

/// Cards in two columns, more on a wide screen. Each row is as high as its texts need. A sliver.
class CardGrid extends StatelessWidget {
  const CardGrid({super.key, required this.count, required this.card});
  final int count;
  final Widget Function(int index) card;

  @override
  Widget build(BuildContext context) => SliverLayoutBuilder(
    builder: (context, space) {
      final columns = max(2, space.crossAxisExtent ~/ 200);
      return SliverList.separated(
        itemCount: (count / columns).ceil(),
        separatorBuilder: (_, _) => const SizedBox(height: 16),
        itemBuilder: (_, row) => Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 16,
          children: [
            for (var i = row * columns; i < (row + 1) * columns; i++)
              Expanded(child: i < count ? card(i) : const SizedBox()),
          ],
        ),
      );
    },
  );
}

// ------ While loading ------

class SongBones extends StatelessWidget {
  const SongBones(this.count, {super.key});
  final int count;

  @override
  Widget build(BuildContext context) => Pulse(
    child: Column(
      children: [
        for (var i = 0; i < count; i++)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            child: Row(
              spacing: 12,
              children: [
                Bone(width: 40, height: 40),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 6,
                    children: [Bone(width: 160, height: 14), Bone(width: 96, height: 11)],
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}

class CardBones extends StatelessWidget {
  const CardBones({super.key});

  @override
  Widget build(BuildContext context) => Pulse(
    child: Shelf(
      children: [
        for (var i = 0; i < 4; i++)
          const Padding(
            padding: EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                AspectRatio(aspectRatio: 1, child: Bone(radius: 8)),
                Bone(width: 100, height: 14),
                Bone(width: 64, height: 11),
              ],
            ),
          ),
      ],
    ),
  );
}

// ------ Pages ------

/// A page that scrolls. Pulling it down asks the backend again.
class Screen extends StatelessWidget {
  const Screen({super.key, required this.slivers, this.onRefresh, this.controller, this.top = 24});
  final List<Widget> slivers;
  final Future<void> Function()? onRefresh;
  final ScrollController? controller;
  final double top;

  @override
  Widget build(BuildContext context) {
    final page = CustomScrollView(
      controller: controller,
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(16, top, 16, 48),
          sliver: SliverMainAxisGroup(slivers: slivers),
        ),
      ],
    );
    if (onRefresh == null) return page;
    return RefreshIndicator(onRefresh: onRefresh!, color: brand400, backgroundColor: neutral900, child: page);
  }
}

/// A box between slivers, with room above it.
Widget box(Widget child, {double top = 0}) => SliverToBoxAdapter(
  child: Padding(
    padding: EdgeInsets.only(top: top),
    child: child,
  ),
);

/// Songs, built as they scroll into view. A sliver.
Widget songList(
  List<Track> tracks,
  void Function(Track track) onPlay, {
  bool numbered = true,
  void Function(Track track)? onRemove,
}) => SliverList.builder(
  itemCount: tracks.length,
  itemBuilder: (_, i) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: SongRow(tracks[i], index: numbered ? i : null, onPlay: onPlay, onRemove: onRemove),
  ),
);

class PageTitle extends StatelessWidget {
  const PageTitle(this.title, {super.key, this.subtitle, this.trailing});
  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Row(
    spacing: 16,
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 4,
          children: [
            Semantics(
              header: true,
              child: Text(title, style: display(26, weight: FontWeight.w800)),
            ),
            if (subtitle != null) Text(subtitle!, style: text(12, color: neutral400)),
          ],
        ),
      ),
      ?trailing,
    ],
  );
}

/// A titled part of a page.
class Section extends StatelessWidget {
  const Section(this.title, {super.key, this.subtitle, this.onSeeAll, this.trailing, required this.child});
  final String title;
  final String? subtitle;
  final VoidCallback? onSeeAll;
  final Widget? trailing;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(header: true, child: Text(title, style: display(20))),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text(12, color: neutral400),
                  ),
              ],
            ),
          ),
          if (onSeeAll != null)
            Tap(
              label: 'See all, $title',
              onTap: onSeeAll,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 0, 4),
                child: Row(
                  children: [
                    Text(
                      'See all',
                      style: text(12, weight: FontWeight.w600, color: neutral400),
                    ),
                    const Icon(LucideIcons.chevronRight, size: 16, color: neutral400),
                  ],
                ),
              ),
            ),
          ?trailing,
        ],
      ),
      const SizedBox(height: 16),
      // A shelf stays where you swiped it to while the page scrolls away and back.
      KeyedSubtree(key: PageStorageKey(title), child: child),
    ],
  );
}

/// Parts of a page that ask the backend for something only when they come near. A sliver.
Widget sections(List<Widget> parts) => SliverList.builder(
  itemCount: parts.length,
  itemBuilder: (_, i) => Padding(padding: const EdgeInsets.only(top: 36), child: parts[i]),
);

/// A part of a page that shows the answer to one request. If it fails, the rest of the page doesn't.
class Fetch extends ConsumerWidget {
  const Fetch(this.path, {super.key, required this.what, required this.bones, required this.builder});
  final String path;

  /// For "Unable to load …".
  final String what;
  final Widget bones;
  final Widget Function(Object? data) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final answer = ref.watch(remote(path)), last = answerOrLast(ref, path);
    if (!answer.hasValue && last != null) return builder(last);
    return answer.show(what: what, bones: bones, retry: () => ref.invalidate(remote(path)), builder: builder);
  }
}

/// 404 when it doesn't exist, 403 when it's someone else's. The catalogue doesn't always use the number.
int? problemWith(Object? error) => switch (error) {
  ApiError(:final message) when message.toLowerCase().contains('not found') => 404,
  ApiError(:final status) => status,
  _ => null,
};

extension ShowAnswer<T> on AsyncValue<T> {
  /// What was there stays while it's asked for again, even if that fails.
  Widget show({
    required String what,
    required Widget bones,
    required VoidCallback retry,
    required Widget Function(T data) builder,
  }) {
    if (hasValue) return builder(value as T);
    if (isLoading) return bones;
    return Problem(title: 'Unable to load $what', message: '$error', retry: 'Retry', onRetry: retry);
  }
}
