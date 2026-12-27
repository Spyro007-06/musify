import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../app.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets/basics.dart';
import '../widgets/head.dart';
import '../widgets/media.dart';
import '../widgets/playlists.dart';

class PlaylistScreen extends ConsumerStatefulWidget {
  const PlaylistScreen(this.id, {super.key});
  final String id;

  @override
  ConsumerState<PlaylistScreen> createState() => _PlaylistScreenState();
}

class _PlaylistScreenState extends ConsumerState<PlaylistScreen> {
  bool _ordering = false;

  /// The songs after a change, until the backend's own list has it too.
  List<Track>? _changed;
  int _saving = 0;
  Future<void> _last = Future.value();

  /// Shows a change at once. The backend gets them one after the other, or an older order could win.
  Future<void> _change(List<Track> tracks, Future<Object?> Function() save, {String? failed}) async {
    setState(() => _changed = tracks);
    _saving++;
    await (_last = _last.then((_) async {
      try {
        await save();
      } on ApiError catch (e) {
        toast(failed ?? e.message, kind: Tone.error);
      }
    }));
    if (--_saving > 0) return;
    playlistsChanged(widget.id);
    try {
      await container.read(remote(playlistPath(widget.id)).future);
    } on ApiError {
      // Then the list from before is still there.
    }
    if (mounted && _saving == 0) setState(() => _changed = null);
  }

  void _move(List<Track> tracks, int from, int to) {
    final next = [...tracks];
    next.insert(to, next.removeAt(from));
    _change(
      next,
      () => api.put('${playlistPath(widget.id)}/tracks/order', {
        'trackIds': [for (final t in next) t.id],
      }),
      failed: "Couldn't save the new order.",
    );
  }

  void _remove(List<Track> tracks, Track track) => _change([
    for (final t in tracks)
      if (t.id != track.id) t,
  ], () => api.delete('${playlistPath(widget.id)}/tracks/${Uri.encodeComponent(track.id)}'));

  void _options(Playlist playlist, {required bool canOrder}) => showSheet<void>(context, [
    SheetHead(LucideIcons.listMusic, playlist.title, 'Your playlist'),
    SheetRow(
      const Icon(LucideIcons.import, size: 20, color: neutral400),
      'Import songs',
      () => showImport(context, into: playlist),
      detail: 'From another music app, by link or screenshots',
    ),
    SheetRow(
      const Icon(LucideIcons.pencil, size: 20, color: neutral400),
      'Edit details',
      () => showPlaylistForm(context, playlist: playlist),
    ),
    if (canOrder)
      SheetRow(
        const Icon(LucideIcons.arrowUpDown, size: 20, color: neutral400),
        'Reorder',
        () => setState(() => _ordering = true),
      ),
    SheetRow(
      const Icon(LucideIcons.trash2, size: 20, color: danger400),
      'Delete',
      () => askToDelete(context, playlist),
      color: danger400,
    ),
  ]);

  @override
  Widget build(BuildContext context) {
    final path = playlistPath(widget.id);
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
    final playlist = Playlist(answer.value as Json), tracks = _changed ?? playlist.tracks, mine = isMine(playlist);
    final title = playlist.title.isEmpty ? 'Playlist' : playlist.title;
    if (_ordering && tracks.length > 1) return _order(title, tracks);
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
              IconTap(
                LucideIcons.share2,
                label: 'Share playlist',
                area: 48,
                color: Colors.white,
                fill: const Color(0x14ffffff),
                onTap: () => sharePlaylist(playlist),
              ),
              if (mine)
                IconTap(
                  LucideIcons.ellipsis,
                  label: 'Playlist options',
                  area: 48,
                  color: Colors.white,
                  fill: const Color(0x14ffffff),
                  onTap: () => _options(playlist, canOrder: tracks.length > 1),
                ),
            ],
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 24)),
        if (tracks.isEmpty)
          box(
            Blank(
              mine
                  ? 'Import songs from another music app, or tap “Add to playlist” in the menu of any song.'
                  : 'The creator has not added any songs to this playlist yet.',
              title: 'This playlist is empty',
              icon: LucideIcons.listMusic,
              action: mine
                  ? Pill(
                      'Import songs',
                      icon: LucideIcons.import,
                      onTap: () => showImport(context, into: playlist),
                    )
                  : null,
            ),
          )
        else
          songList(
            tracks,
            (track) => player.playFrom(title, track, tracks),
            onRemove: mine ? (track) => _remove(tracks, track) : null,
          ),
      ],
    );
  }

  Widget _order(String title, List<Track> tracks) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (left, _) {
      if (!left) setState(() => _ordering = false);
    },
    child: Screen(
      slivers: [
        box(
          PageTitle(
            title,
            subtitle: 'Drag the handles to change the order, or tap an arrow.',
            trailing: Pill('Done', icon: LucideIcons.check, onTap: () => setState(() => _ordering = false)),
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 16)),
        SliverReorderableList(
          itemCount: tracks.length,
          onReorderItem: (from, to) => _move(tracks, from, to),
          proxyDecorator: (child, _, _) => Material(color: neutral800, elevation: 6, child: child),
          itemBuilder: (_, i) => Row(
            key: ValueKey(tracks[i].id),
            spacing: 12,
            children: [
              Cover(tracks[i].artwork, size: 40),
              Expanded(child: SongTitle(tracks[i])),
              IconTap(
                LucideIcons.arrowUp,
                label: 'Move ${tracks[i].title} up',
                onTap: i == 0 ? null : () => _move(tracks, i, i - 1),
              ),
              ReorderableDragStartListener(
                index: i,
                child: Semantics(
                  label: 'Reorder ${tracks[i].title}',
                  child: const SizedBox.square(
                    dimension: 56,
                    child: Icon(LucideIcons.menu, size: 18, color: neutral500),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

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
