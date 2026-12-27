import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../app.dart';
import '../models.dart';
import '../phone.dart';
import '../theme.dart';
import '../widgets/basics.dart';
import '../widgets/head.dart';
import '../widgets/media.dart';

class AlbumScreen extends ConsumerWidget {
  const AlbumScreen(this.id, {super.key});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final path = '/music/albums/${Uri.encodeComponent(id)}';
    final answer = ref.watch(remote(path));
    final album = answer.value is Json ? Album(answer.value as Json) : null;
    // Some ids lead to an entry without anything in it, instead of an error.
    final blank = album != null && '${album.id ?? ''}${album.title}${album.artist?.name ?? ''}'.isEmpty;
    if (blank || album == null && problemWith(answer.error) == 404) {
      return Screen(
        slivers: [
          box(
            Missing(
              icon: LucideIcons.disc3,
              title: 'Album Not Found',
              message: 'The album you are looking for does not exist, has been removed, or could not be found in the catalog.',
              actions: [
                Pill('Search Music', icon: LucideIcons.search, onTap: () => router.go('/search')),
                GhostPill('Home', icon: LucideIcons.arrowLeft, size: 14, height: 44, onTap: () => router.go('/home')),
              ],
            ),
          ),
        ],
      );
    }
    if (album == null) {
      return Screen(
        slivers: [
          box(
            answer.isLoading
                ? const PageBones(rows: SongBones(6))
                : Problem(
                    full: true,
                    title: 'Failed to Load Album',
                    message: '${answer.error ?? 'A network error occurred while loading this album.'}',
                    onRetry: () => ref.invalidate(remote(path)),
                  ),
          ),
        ],
      );
    }
    final tracks = album.tracks;
    return Screen(
      onRefresh: () => ref.refresh(remote(path).future),
      slivers: [
        box(_head(album, tracks)),
        if (tracks.isEmpty)
          box(
            top: 24,
            const Blank(
              'This release currently does not have any playable songs available.',
              title: 'No tracks in this album',
              icon: LucideIcons.disc3,
            ),
          )
        else ...[
          box(
            top: 20,
            ExcludeSemantics(
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                margin: const EdgeInsets.only(bottom: 8),
                decoration: const BoxDecoration(
                  border: Border(bottom: BorderSide(color: Color(0x1affffff))),
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 30,
                      child: Text(
                        '#',
                        style: text(12, weight: FontWeight.w600, color: neutral400),
                      ),
                    ),
                    Text(
                      'TITLE',
                      style: text(12, weight: FontWeight.w600, color: neutral400).copyWith(letterSpacing: .6),
                    ),
                  ],
                ),
              ),
            ),
          ),
          songList(tracks, (track) => player.playFrom(album.title, track, tracks)),
        ],
      ],
    );
  }

  Widget _head(Album album, List<Track> tracks) {
    final artist = album.artist, artistId = artist?.id;
    final count = tracks.isEmpty ? album.tracksCount ?? 0 : tracks.length;
    return PageHead(
      picture: Cover(album.artwork, size: 176, radius: 16, icon: LucideIcons.disc3),
      glow: album.artwork,
      badges: [
        Chipped((album.type ?? 'ALBUM').toUpperCase(), color: brand400),
        if ((album.genre ?? '').isNotEmpty) Chipped(album.genre!),
      ],
      title: album.title,
      lines: [
        if (artist != null)
          if ((artistId ?? '').isEmpty || artistId == 'various-artists')
            Fact(artist.name, color: Colors.white)
          else
            Tap(
              onTap: () => open('/artists/$artistId'),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Fact(artist.name, color: brand400),
              ),
            ),
        if (album.releaseYear != null) Fact('${album.releaseYear}'),
        Fact(pluralize(count, 'song')),
        if (tracks.isNotEmpty) Fact(formatTotal(tracks, seconds: true), color: neutral400),
      ],
      actions: [
        ListenableBuilder(
          listenable: player,
          builder: (context, _) {
            final playing = isPlayingFrom(album.title, tracks);
            return Pill(
              playing ? 'Pause' : 'Play',
              spoken: playing ? 'Pause album' : 'Play all tracks',
              icon: playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
              height: 48,
              buzz: true,
              onTap: tracks.isEmpty ? null : () => playAll(album.title, tracks),
            );
          },
        ),
        if (tracks.length > 1)
          IconTap(
            LucideIcons.shuffle,
            label: 'Shuffle play album',
            area: 48,
            color: Colors.white,
            fill: const Color(0x14ffffff),
            buzz: true,
            onTap: () => player.playFrom(album.title, tracks[Random().nextInt(tracks.length)], tracks),
          ),
        IconTap(
          LucideIcons.share2,
          label: 'Share album',
          area: 48,
          color: Colors.white,
          fill: const Color(0x14ffffff),
          onTap: () => shareLink('Listen to "${album.title}" on MUSIFY', '$website/albums/${Uri.encodeComponent(id)}'),
        ),
      ],
    );
  }
}
