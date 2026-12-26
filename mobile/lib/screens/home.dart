import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api.dart';
import '../app.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets/basics.dart';
import '../widgets/head.dart';
import '../widgets/media.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  static const _trending = '/music/trending', _hits = '/music/top-hits', _releases = '/music/new-releases';

  @override
  void initState() {
    super.initState();
    // Without a connection the app starts with the saved songs. A tap on Home later on stays here.
    if (!starting) return;
    starting = false;
    var first = true;
    ref.listenManual(remote(_trending), (_, answer) {
      if (!first || answer.isLoading) return;
      first = false;
      final offline = answer.error is ApiError && (answer.error! as ApiError).status == 0;
      if (!offline || downloads.songs.isEmpty || router.state.uri.path != '/home') return;
      router.go('/library/downloads');
      toast('No connection. Here are the songs saved on your phone.');
    });
  }

  @override
  Widget build(BuildContext context) {
    final recent = Track.list(ref.watch(remote(recentSongs)).value);
    final trending = dealt(Track.list(ref.watch(remote(_trending)).value), (t) => t.id);
    return Screen(
      top: 16,
      onRefresh: () async {
        for (final path in [_hits, _releases, recentSongs, '/playlists']) {
          ref.invalidate(remote(path));
        }
        return ref.refresh(remote(_trending).future);
      },
      slivers: [
        if (ref.watch(updateReady).value ?? false) box(const _Update()),
        box(const _Greeting()),
        box(top: 20, _shortcuts(recent, trending)),
        if (recent.isNotEmpty)
          box(
            top: 36,
            Section(
              'Recents',
              onSeeAll: () => open('/library/recently-played'),
              child: Shelf(
                children: [
                  for (final track in recent.take(12))
                    SongCard(track, onPlay: (t) => player.playFrom('Recently Played', t, recent)),
                ],
              ),
            ),
          ),
        box(_Hits(_hits)),
        box(
          top: 36,
          Section(
            'Trending Now',
            subtitle: 'The most played and viral tracks this week',
            child: Fetch(
              _trending,
              what: 'trending now',
              bones: const CardBones(),
              builder: (_) => trending.isEmpty
                  ? const Blank('No items available at this time.')
                  : Shelf(
                      children: [
                        for (final track in trending.take(12))
                          SongCard(track, onPlay: (t) => player.playFrom('Trending Now', t, trending)),
                      ],
                    ),
            ),
          ),
        ),
        box(
          top: 36,
          Section(
            'New Releases',
            subtitle: 'Fresh albums and singles just dropped',
            child: Fetch(
              _releases,
              what: 'new releases',
              bones: const CardBones(),
              builder: (data) {
                final albums = dealt(Album.list(data), (a) => a.id);
                return albums.isEmpty
                    ? const Blank('No items available at this time.')
                    : Shelf(children: [for (final album in albums.take(12)) MediaCard.album(album)]);
              },
            ),
          ),
        ),
      ],
    );
  }

  /// Eight things you're likely to want: liked songs, playlists, albums and songs you've been playing.
  Widget _shortcuts(List<Track> recent, List<Track> trending) {
    final playlists = Playlist.list(ref.watch(remote('/playlists')).value).where((p) => !p.isSoundtrack).take(2);
    final albums = <String, (Album, String?)>{};
    for (final track in recent) {
      final album = track.album;
      if ((album?.id ?? '').isNotEmpty && albums.length < 3) {
        albums.putIfAbsent(album!.id!, () => (album, album.artwork ?? track.artwork));
      }
    }
    final songs = recent.isEmpty ? trending : recent;
    final source = recent.isEmpty ? 'Trending Now' : 'Recently Played';
    final all = [
      _Shortcut('Liked Songs', null, () => open('/library/liked')),
      for (final p in playlists) _Shortcut(p.title, p.cover, () => open('/playlists/${Uri.encodeComponent(p.id)}')),
      for (final (album, cover) in albums.values) _Shortcut(album.title, cover, () => open('/albums/${album.id}')),
      for (final track in songs)
        if (!albums.containsKey(track.album?.id))
          _Shortcut(track.title, track.artwork, () => playOrPause(track, (t) => player.playFrom(source, t, songs))),
    ].take(8).toList();
    return Column(
      spacing: 8,
      children: [
        for (var i = 0; i < all.length; i += 2)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                Expanded(child: all[i]),
                Expanded(child: i + 1 < all.length ? all[i + 1] : const SizedBox()),
              ],
            ),
          ),
      ],
    );
  }
}

class _Update extends StatelessWidget {
  const _Update();

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 20),
    padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
    decoration: BoxDecoration(
      color: surface,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: neutral800),
    ),
    child: Row(
      spacing: 12,
      children: [
        Expanded(child: Text('A new version of Musify is ready.', style: text(14))),
        Pill(
          'Download',
          // The browser downloads it, and Android then offers to install it over this one.
          onTap: () =>
              launchUrl(Uri.parse(apiAddress).resolve('/musify-beta.apk'), mode: LaunchMode.externalApplication),
        ),
      ],
    ),
  );
}

class _Greeting extends StatelessWidget {
  const _Greeting();

  @override
  Widget build(BuildContext context) {
    final hour = DateTime.now().hour, user = api.user;
    final name = [
      user?.displayName,
      user?.username,
    ].firstWhere((n) => (n ?? '').isNotEmpty, orElse: () => 'Music Lover');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 12,
      children: [
        const Chipped('Personalized For You', icon: LucideIcons.sparkles, color: brand400),
        Semantics(
          header: true,
          child: Text.rich(
            TextSpan(
              text:
                  '${hour < 12
                      ? 'Good morning'
                      : hour < 17
                      ? 'Good afternoon'
                      : 'Good evening'}, ',
              children: [
                TextSpan(
                  text: name,
                  style: const TextStyle(color: brand400),
                ),
              ],
            ),
            style: display(28),
          ),
        ),
      ],
    );
  }
}

class _Shortcut extends StatelessWidget {
  const _Shortcut(this.title, this.cover, this.onTap);
  final String title;

  /// None for the liked songs, which have a heart.
  final String? cover;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tap(
    onTap: onTap,
    child: Container(
      clipBehavior: Clip.antiAlias,
      constraints: const BoxConstraints(minHeight: 56),
      decoration: BoxDecoration(color: const Color(0x12ffffff), borderRadius: BorderRadius.circular(6)),
      child: Row(
        spacing: 10,
        children: [
          if (title == 'Liked Songs' && cover == null)
            Container(
              width: 56,
              height: 56,
              decoration: const BoxDecoration(gradient: LinearGradient(colors: [Color(0xff4f46e5), brand500])),
              child: const Icon(Icons.favorite_rounded, color: Colors.white),
            )
          else
            Cover(cover, size: 56, radius: 0),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: text(12, weight: FontWeight.w600, height: 1.25),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Ten of the most played playlists. With one or two the row would look broken, so then it stays away.
class _Hits extends ConsumerWidget {
  const _Hits(this.path);
  final String path;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final answer = ref.watch(remote(path));
    final playlists = dealt(Playlist.list(answer.value), (p) => p.id).take(10);
    if (answer.hasValue && playlists.length < 3) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 36),
      child: Section(
        "Today's biggest hits",
        child: Fetch(
          path,
          what: "today's biggest hits",
          bones: const CardBones(),
          builder: (_) => Shelf(
            children: [
              for (final playlist in playlists) MediaCard.playlist(playlist, corners: [_PlayPlaylist(playlist)]),
            ],
          ),
        ),
      ),
    );
  }
}

/// Plays a playlist without opening it. Its songs have to be fetched first.
class _PlayPlaylist extends StatefulWidget {
  const _PlayPlaylist(this.playlist);
  final Playlist playlist;

  @override
  State<_PlayPlaylist> createState() => _PlayPlaylistState();
}

class _PlayPlaylistState extends State<_PlayPlaylist> {
  bool _busy = false;

  Future<void> _play() async {
    final title = widget.playlist.title, path = '/playlists/${Uri.encodeComponent(widget.playlist.id)}';
    if (player.queue.source == title && player.current != null) return player.toggle();
    setState(() => _busy = true);
    try {
      final tracks = Playlist(await api.get(path) as Json).tracks;
      tracks.isEmpty ? open(path) : player.playFrom(title, tracks.first, tracks);
    } on ApiError catch (e) {
      toast(e.message, kind: Tone.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.bottomRight,
    child: Padding(
      padding: const EdgeInsets.all(8),
      child: ListenableBuilder(
        listenable: player,
        builder: (context, _) {
          final playing = player.playing && player.queue.source == widget.playlist.title;
          return PlayDisc(
            playing: playing,
            busy: _busy,
            label: '${playing ? 'Pause' : 'Play'} ${widget.playlist.title}',
            onTap: _play,
          );
        },
      ),
    ),
  );
}
