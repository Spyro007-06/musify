import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets/basics.dart';
import '../widgets/head.dart';
import '../widgets/media.dart';
import '../widgets/playlists.dart';

const _violet = [accent500, Color(0xff4f46e5)];
const _teal = [brand500, Color(0xff0d9488)];

void _playLiked(Track track) => player.playFrom('Liked Songs', track, _likedNow());
List<Track> _likedNow() => likes.applyTo(container.read(likedSongs).value ?? const []);

class LibraryScreen extends ConsumerWidget {
  const LibraryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => ListenableBuilder(
    listenable: Listenable.merge([likes, downloads]),
    builder: (context, _) {
      final likedAnswer = ref.watch(likedSongs), recentAnswer = ref.watch(remote(recentSongs));
      final liked = likedAnswer.hasValue ? likes.applyTo(likedAnswer.value!) : null;
      final recent = recentAnswer.hasValue ? Track.list(recentAnswer.value) : null;
      final playlistAnswer = ref.watch(remote('/playlists'));
      final playlists = playlistAnswer.hasValue ? Playlist.list(playlistAnswer.value) : null;
      final saved = downloads.songs.length;
      return Screen(
        onRefresh: () async {
          ref
            ..invalidate(likedSongs)
            ..invalidate(remote('/playlists'));
          return ref.refresh(remote(recentSongs).future);
        },
        slivers: [
          box(
            const PageTitle(
              'Your Library',
              subtitle: 'Your collection of liked songs, playlists, and listening history.',
            ),
          ),
          box(
            top: 20,
            Column(
              spacing: 12,
              children: [
                _Tile(
                  'Liked Songs',
                  liked == null ? 'Favorite tracks' : pluralize(liked.length, 'track'),
                  icon: Icons.favorite_rounded,
                  colors: _violet,
                  iconColor: Colors.white,
                  tint: accent950,
                  path: '/library/liked',
                  play: liked,
                  playLabel: 'Play all liked songs',
                ),
                _Tile(
                  'Recently Played',
                  recent == null ? 'Listening history' : pluralize(recent.length, 'track'),
                  icon: LucideIcons.history,
                  colors: _teal,
                  tint: brand950,
                  path: '/library/recently-played',
                  play: recent,
                  playLabel: 'Play all recently played tracks',
                ),
                _Tile(
                  'Playlists',
                  playlists == null ? 'Curated collections' : _summary(playlists),
                  icon: LucideIcons.listMusic,
                  colors: const [warning500, Color(0xffea580c)],
                  tint: const Color(0xff451a03),
                  path: '/library/playlists',
                ),
                _Tile(
                  'Downloads',
                  saved == 0 ? 'Songs saved in Musify' : '${pluralize(saved, 'song')} saved in Musify',
                  icon: LucideIcons.download,
                  colors: const [brand400, brand600],
                  tint: brand950,
                  path: '/library/downloads',
                ),
                const _Tile(
                  'Your Stats',
                  'Your month in music',
                  icon: LucideIcons.chartColumn,
                  colors: [accent300, accent600],
                  tint: accent950,
                  path: '/library/stats',
                ),
              ],
            ),
          ),
          box(
            top: 36,
            Section(
              'Recently Played',
              subtitle: "Tracks you've listened to recently",
              onSeeAll: () => open('/library/recently-played'),
              child: recentAnswer.show(
                what: 'recently played',
                bones: const SongBones(6),
                retry: () => ref.invalidate(remote(recentSongs)),
                builder: (_) => _firstSix(
                  recent!,
                  (t) => player.playFrom('Recently Played', t, recent),
                  'Tracks you stream will appear here. Listen to music across MUSIFY to build your listening history.',
                ),
              ),
            ),
          ),
          box(
            top: 36,
            Section(
              'Liked Songs',
              subtitle: 'Your favorite songs in one place',
              onSeeAll: () => open('/library/liked'),
              child: likedAnswer.show(
                what: 'liked songs',
                bones: const SongBones(6),
                retry: () => ref.invalidate(likedSongs),
                builder: (_) => _firstSix(
                  liked!,
                  _playLiked,
                  'No liked tracks yet. Tap the heart icon on any song to add it to your library.',
                ),
              ),
            ),
          ),
          box(
            top: 36,
            Section(
              'Your Playlists',
              subtitle: "Playlists you've created and curated sound collections",
              onSeeAll: () => open('/library/playlists'),
              child: playlistAnswer.show(
                what: 'your playlists',
                bones: const CardBones(),
                retry: () => ref.invalidate(remote('/playlists')),
                builder: (_) => playlists!.isEmpty
                    ? Blank(
                        "You don't have any playlists yet.",
                        action: Pill('Create Playlist', icon: LucideIcons.plus, onTap: () => showPlaylistForm(context)),
                      )
                    : Shelf(children: [for (final p in playlists.take(6)) MediaCard.playlist(p)]),
              ),
            ),
          ),
        ],
      );
    },
  );

  Widget _firstSix(List<Track> tracks, void Function(Track track) onPlay, String empty) => tracks.isEmpty
      ? Blank(empty)
      : Column(
          spacing: 4,
          children: [for (final (i, track) in tracks.take(6).indexed) SongRow(track, index: i, onPlay: onPlay)],
        );
}

/// 3 playlists · 12 albums
String _summary(List<Playlist> playlists) {
  final albums = playlists.where((p) => p.isSoundtrack).length, own = playlists.length - albums;
  return [pluralize(own, 'playlist'), if (albums > 0) pluralize(albums, 'album')].join(' · ');
}

class _Tile extends StatelessWidget {
  const _Tile(
    this.title,
    this.line, {
    required this.icon,
    required this.colors,
    this.iconColor = Colors.black,
    required this.tint,
    required this.path,
    this.play,
    this.playLabel = '',
  });

  final String title, line, path, playLabel;
  final IconData icon;
  final List<Color> colors;
  final Color iconColor, tint;

  /// Songs to play without opening the page.
  final List<Track>? play;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: colors.first.withValues(alpha: .2)),
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [tint.withValues(alpha: .5), neutral900.withValues(alpha: .6), Colors.black],
      ),
    ),
    child: Row(
      children: [
        Expanded(
          child: Tap(
            label: '$title, $line',
            onTap: () => open(path),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 8, 16),
              child: Row(
                spacing: 14,
                children: [
                  IconCover(icon, colors, size: 48, color: iconColor),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: text(16, weight: FontWeight.w700)),
                        Text(line, style: text(12, color: neutral400)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (play case final tracks? when tracks.isNotEmpty)
          PlayAll(source: title, tracks: tracks, label: playLabel, size: 44, fill: colors.first, color: iconColor)
        else
          const ExcludeSemantics(child: Icon(LucideIcons.arrowRight, size: 16, color: neutral500)),
        const SizedBox(width: 16),
      ],
    ),
  );
}

class LikedScreen extends ConsumerWidget {
  const LikedScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => ListenableBuilder(
    listenable: likes,
    builder: (context, _) {
      final answer = ref.watch(likedSongs);
      final tracks = answer.hasValue ? likes.applyTo(answer.value!) : const <Track>[];
      final user = api.user;
      return Screen(
        onRefresh: () => ref.refresh(likedSongs.future),
        slivers: [
          box(
            PageHead(
              picture: const IconCover(Icons.favorite_rounded, [accent600, accent500, Color(0xff4f46e5)]),
              tint: accent950,
              badges: const [Chipped('Playlist', color: accent300)],
              title: 'Liked Songs',
              lines: [
                Fact(user?.displayName ?? user?.username ?? '', color: Colors.white),
                Fact(pluralize(tracks.length, 'song')),
                if (tracks.isNotEmpty) Fact(formatTotal(tracks), color: neutral400),
              ],
              actions: [
                if (tracks.isNotEmpty)
                  PlayAll(
                    source: 'Liked Songs',
                    tracks: tracks,
                    label: 'Play all liked songs',
                    fill: accent500,
                    color: Colors.white,
                  ),
              ],
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
          if (tracks.isNotEmpty)
            songList(tracks, _playLiked)
          else if (answer.isLoading)
            box(const SongBones(8))
          else if (answer.hasError)
            box(
              Problem(
                title: 'Failed to load liked songs',
                message: '${answer.error}',
                onRetry: () => ref.invalidate(likedSongs),
              ),
            )
          else
            box(
              Blank(
                'Save songs you love by tapping the heart icon on any track row, card, or player across MUSIFY.',
                title: 'Songs you like will appear here',
                icon: Icons.favorite_border_rounded,
                action: Pill('Discover Music', fill: Colors.white, onTap: () => router.go('/search')),
              ),
            ),
        ],
      );
    },
  );
}

class RecentScreen extends ConsumerWidget {
  const RecentScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final answer = ref.watch(remote(recentSongs));
    final tracks = Track.list(answer.value);
    return Screen(
      onRefresh: () => ref.refresh(remote(recentSongs).future),
      slivers: [
        box(
          PageHead(
            picture: const IconCover(LucideIcons.history, [
              brand500,
              Color(0xff0d9488),
              Color(0xff0891b2),
            ], color: Colors.black),
            tint: brand950,
            badges: const [Chipped('Listening History', color: brand400)],
            title: 'Recently Played',
            lines: [
              Fact(pluralize(tracks.length, 'track')),
              const Fact('Streamed from your sessions', color: neutral400),
            ],
            actions: [
              if (tracks.isNotEmpty)
                PlayAll(source: 'Recently Played', tracks: tracks, label: 'Play all recently played'),
            ],
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 24)),
        if (tracks.isNotEmpty)
          songList(tracks, (track) => player.playFrom('Recently Played', track, tracks))
        else if (answer.isLoading)
          box(const SongBones(8))
        else if (answer.hasError)
          box(
            Problem(
              title: 'Failed to load recently played tracks',
              message: '${answer.error}',
              onRetry: () => ref.invalidate(remote(recentSongs)),
            ),
          )
        else
          box(
            Blank(
              'Tracks you play will automatically appear here as you listen to music across MUSIFY.',
              title: 'No listening history yet',
              icon: LucideIcons.history,
              action: Pill('Start Listening', fill: Colors.white, onTap: () => router.go('/search')),
            ),
          ),
      ],
    );
  }
}

class PlaylistsScreen extends ConsumerStatefulWidget {
  const PlaylistsScreen({super.key});

  @override
  ConsumerState<PlaylistsScreen> createState() => _PlaylistsScreenState();
}

class _PlaylistsScreenState extends ConsumerState<PlaylistsScreen> {
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final answer = ref.watch(remote('/playlists'));
    final playlists = Playlist.list(answer.value);
    final own = [
      for (final p in playlists)
        if (!p.isSoundtrack) p,
    ];
    final albums = [
      for (final p in playlists)
        if (p.isSoundtrack) p,
    ];
    final shown = _all ? albums.length : albums.take(12).length;
    return Screen(
      onRefresh: () => ref.refresh(remote('/playlists').future),
      slivers: [
        box(const PageTitle('Your Playlists', subtitle: 'Playlists you made, and albums from your listening.')),
        box(
          top: 16,
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              Pill('Create Playlist', icon: LucideIcons.plus, onTap: () => showPlaylistForm(context)),
              GhostPill(
                'Import a playlist',
                icon: LucideIcons.import,
                size: 14,
                height: 44,
                onTap: () => showImport(context),
              ),
            ],
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 24)),
        if (playlists.isEmpty)
          box(
            answer.isLoading
                ? const CardBones()
                : answer.hasError
                ? Problem(
                    title: 'Failed to load playlists',
                    message: '${answer.error}',
                    onRetry: () => ref.invalidate(remote('/playlists')),
                  )
                : Blank(
                    'Create custom playlists to organize and curate your favorite music into personal collections.',
                    title: 'No playlists created yet',
                    icon: LucideIcons.listMusic,
                    action: Pill('Explore Music', fill: Colors.white, onTap: () => open('/discover')),
                  ),
          ),
        if (own.isNotEmpty) ...[
          _title('Personal Playlists', null, pluralize(own.length, 'playlist')),
          CardGrid(count: own.length, card: (i) => MediaCard.playlist(own[i])),
          const SliverToBoxAdapter(child: SizedBox(height: 36)),
        ],
        if (albums.isNotEmpty) ...[
          _title(
            'From your listening',
            'Albums you’ve recently played, liked or added to playlists',
            pluralize(albums.length, 'album'),
          ),
          CardGrid(count: shown, card: (i) => MediaCard.playlist(albums[i])),
          if (albums.length > 12)
            box(
              top: 20,
              Center(
                child: GhostPill(
                  _all ? 'Show fewer' : 'Show all ${albums.length}',
                  onTap: () => setState(() => _all = !_all),
                ),
              ),
            ),
        ],
      ],
    );
  }

  Widget _title(String title, String? subtitle, String count) => box(
    Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        spacing: 12,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(header: true, child: Text(title, style: display(20))),
                if (subtitle != null) Text(subtitle, style: text(12, color: neutral400)),
              ],
            ),
          ),
          Text(count, style: text(12, color: neutral400)),
        ],
      ),
    ),
  );
}
