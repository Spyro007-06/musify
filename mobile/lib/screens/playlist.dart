import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets/basics.dart';
import '../widgets/head.dart';
import '../widgets/media.dart';

class PlaylistScreen extends ConsumerWidget {
  const PlaylistScreen(this.id, {super.key});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final path = '/playlists/${Uri.encodeComponent(id)}';
    final answer = ref.watch(remote(path));
    if (answer.value is! Json) {
      return Screen(
        slivers: [
          box(
            answer.isLoading
                ? const PageBones(rows: SongBones(6))
                : _problem(answer.error, () => ref.invalidate(remote(path))),
          ),
        ],
      );
    }
    final playlist = Playlist(answer.value as Json), tracks = playlist.tracks;
    final title = playlist.title.isEmpty ? 'Playlist' : playlist.title;
    return Screen(
      onRefresh: () => ref.refresh(remote(path).future),
      slivers: [
        box(
          PageHead(
            picture: Cover(playlist.cover, size: 160, radius: 16, icon: LucideIcons.listMusic),
            glow: playlist.cover,
            badges: [
              Chipped(playlist.isSoundtrack ? 'Album' : 'Playlist', icon: LucideIcons.sparkles),
              if (!playlist.isSoundtrack)
                playlist.isPublic
                    ? const Chipped('Public', icon: LucideIcons.globe, color: brand400)
                    : const Chipped('Private', icon: LucideIcons.lock, color: warning400),
            ],
            title: title,
            description: playlist.description,
            lines: [
              // Albums that were put together from your listening aren't all soundtracks, so they don't say so.
              Fact(playlist.isSoundtrack ? 'From your listening' : playlist.owner ?? 'MUSIFY', color: Colors.white),
              Fact(pluralize(tracks.length, 'song')),
              if (tracks.isNotEmpty) Fact(formatTotal(tracks), color: neutral400),
            ],
            actions: [
              if (tracks.isNotEmpty) ...[
                PlayAll(source: title, tracks: tracks, label: 'Play all playlist tracks'),
                DownloadAll(id: playlist.id, title: title, tracks: tracks),
              ],
            ],
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 24)),
        if (tracks.isEmpty)
          box(
            const Blank(
              'The creator has not added any songs to this playlist yet.',
              title: 'This playlist is empty',
              icon: LucideIcons.listMusic,
            ),
          )
        else
          songList(tracks, (track) => player.playFrom(title, track, tracks)),
      ],
    );
  }

  Widget _problem(Object? error, VoidCallback retry) => Column(
    spacing: 24,
    children: [
      switch (problemWith(error)) {
        403 => const Problem(
          full: true,
          title: 'Private Playlist',
          message: 'This playlist is private and can only be viewed by its owner.',
          icon: LucideIcons.lock,
          color: warning400,
        ),
        404 => const Problem(
          full: true,
          title: 'Playlist Not Found',
          message: 'The playlist you are looking for does not exist or has been removed.',
          icon: LucideIcons.searchX,
          color: neutral400,
        ),
        _ => Problem(
          full: true,
          title: 'Failed to Load Playlist',
          message: '${error ?? 'An unexpected error occurred while loading this playlist.'}',
          onRetry: retry,
        ),
      },
      GhostPill('Explore Your Playlists', onTap: () => router.go('/library/playlists')),
    ],
  );
}

/// Saves a whole list. The bar above the player shows how far it is.
class DownloadAll extends StatelessWidget {
  const DownloadAll({super.key, required this.id, required this.title, required this.tracks});
  final String id, title;
  final List<Track> tracks;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: downloads,
    builder: (context, _) {
      final coming = downloads.busy && downloads.batch?.id == id;
      final saved = tracks.every((t) => downloads.has(t.id));
      return GhostPill(
        coming
            ? 'Downloading…'
            : saved
            ? 'Downloaded'
            : 'Download all',
        spoken: coming || saved ? null : 'Download all songs in this playlist',
        icon: saved ? LucideIcons.circleCheck : LucideIcons.download,
        size: 14,
        height: 48,
        busy: coming,
        onTap: saved || downloads.busy ? null : () => downloads.saveAll(id, title, tracks),
      );
    },
  );
}
