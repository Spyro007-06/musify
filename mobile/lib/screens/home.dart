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
import 'discover.dart';
import 'stats.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  static const _trending = '/music/trending', _hits = '/music/top-hits', _releases = '/music/new-releases';
  // The first hundred tell enough about your taste.
  static const _liked = '/music/liked?page=1&limit=100';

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
    final liked = Track.list(ref.watch(remote(_liked)).value);
    final picks = Track.list((ref.watch(remote(recommended)).value as Json?)?['tracks']);
    final playlists = Playlist.list(ref.watch(remote('/playlists')).value);
    final soundtracks = playlists.where((p) => p.isSoundtrack);
    final recentAlbums = albumsOf(recent), likedAlbums = dealt(albumsOf(liked), (a) => a.id);

    final yours = favourites([...recent, ...liked]);
    List<Favourite> deal(Iterable<Favourite> artists) => dealt(artists.toList(), (a) => a.artist.id);
    // Six of the twelve you play most, so it isn't the same faces every time.
    final mixes = deal(yours.take(12)).take(6);
    final known = {for (final a in yours.take(12)) a.artist.id};
    final stations = deal(favourites(picks).where((a) => !known.contains(a.artist.id))).take(10);
    // Lesser-known artists have no playlists of their own to search for.
    final star = deal(yours.take(3)).firstOrNull?.artist.name;

    final themes = _themesFor(DateTime.now().hour);
    final shelves = dealt([
      ('hits', const _Playlists("Today's biggest hits", _hits)),
      if (stations.isNotEmpty)
        (
          'stations',
          Section(
            'Recommended Stations',
            child: Shelf(
              children: [
                for (final Favourite(:artist, :cover) in stations)
                  _ArtistMix(
                    artist,
                    cover,
                    title: '${artist.name} Radio',
                    line: 'Songs by ${artist.name}',
                    badge: 'RADIO',
                  ),
              ],
            ),
          ),
        ),
      if (mixes.isNotEmpty)
        (
          'mixes',
          Section(
            'Your top mixes',
            child: Shelf(
              children: [
                for (final Favourite(:artist, :cover, :others) in mixes)
                  _ArtistMix(
                    artist,
                    cover,
                    title: '${artist.name} Mix',
                    line: others.isEmpty ? 'The best of ${artist.name}' : '${others.take(3).join(', ')} and more',
                    badge: 'MIX',
                  ),
              ],
            ),
          ),
        ),
      ('trending', _trendingNow(trending)),
      ('releases', _newReleases({for (final a in yours) a.artist.id})),
    ], (shelf) => shelf.$1);

    return Screen(
      top: 16,
      onRefresh: () {
        ref.invalidate(remote);
        return ref.refresh(remote(_trending).future);
      },
      slivers: [
        if (ref.watch(updateReady).value ?? false) box(const _Update()),
        box(const _Greeting()),
        box(top: 20, _shortcuts(playlists.where((p) => !p.isSoundtrack), recent, trending)),
        sections([
          const _Moods(),
          _Picks({for (final track in trending.take(12)) track.id}),
          if (recent.isNotEmpty)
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
          // A row of playlists after each shelf, and the rest of them at the end.
          for (var i = 0; i < themes.length; i++) ...[
            if (i < shelves.length) shelves[i].$2,
            _Playlists(themes[i].$1, '/music/mood/${Uri.encodeComponent(themes[i].$2)}'),
          ],
          if (recentAlbums.isNotEmpty) Section('Jump back in', child: _albums(recentAlbums)),
          if (soundtracks.isNotEmpty)
            Section(
              'From your listening',
              onSeeAll: () => open('/library/playlists'),
              child: Shelf(children: [for (final playlist in soundtracks.take(12)) MediaCard.playlist(playlist)]),
            ),
          if (star != null) _Playlists('Discover more from $star', '/music/mood/${Uri.encodeComponent(star)}'),
          if (likedAlbums.isNotEmpty)
            Section(
              'Albums featuring songs you like',
              onSeeAll: () => open('/library/liked'),
              child: _albums(likedAlbums),
            ),
          Section(
            'Discover',
            subtitle: 'Your personalized mixtape, fresh drops, and artists picked for you',
            onSeeAll: () => open('/discover'),
            child: const DiscoverWeekly(),
          ),
          Section(
            'Explore Genres & Categories',
            subtitle: 'Browse top genres, regional hits, and cultural sounds',
            onSeeAll: () => open('/browse'),
            child: const Genres(),
          ),
        ]),
      ],
    );
  }

  Widget _albums(List<Album> albums) => Shelf(children: [for (final a in albums.take(12)) MediaCard.album(a)]);

  Widget _trendingNow(List<Track> trending) => Section(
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
  );

  /// New music from artists you play comes first.
  Widget _newReleases(Set<String?> yours) => Section(
    'New Releases',
    subtitle: 'Fresh albums and singles just dropped',
    child: Fetch(
      _releases,
      what: 'new releases',
      bones: const CardBones(),
      builder: (data) {
        final albums = dealt(Album.list(data), (a) => a.id);
        bool isYours(Album album) => yours.contains(album.artist?.id);
        return albums.isEmpty
            ? const Blank('No items available at this time.')
            : _albums([...albums.where(isYours), ...albums.where((a) => !isYours(a))]);
      },
    ),
  );

  /// Eight things you're likely to want: liked songs, playlists, albums and songs you've been playing.
  Widget _shortcuts(Iterable<Playlist> playlists, List<Track> recent, List<Track> trending) {
    final albums = albumsOf(recent).take(3), shown = {for (final album in albums) album.id};
    final songs = recent.isEmpty ? trending : recent;
    final source = recent.isEmpty ? 'Trending Now' : 'Recently Played';
    return Pairs(
      [
        _Shortcut('Liked Songs', null, () => open('/library/liked')),
        for (final p in playlists.take(2)) _Shortcut(p.title, p.cover, () => open(playlistPath(p.id))),
        for (final album in albums) _Shortcut(album.title, album.artwork, () => open('/albums/${album.id}')),
        for (final track in songs)
          if (!shown.contains(track.album?.id))
            _Shortcut(track.title, track.artwork, () => playOrPause(track, (t) => player.playFrom(source, t, songs))),
      ].take(8).toList(),
    );
  }
}

/// Rows of playlists: the title, what to search for, and when it fits.
const _themes = [
  ('Devotional', 'devotional', 'morning'),
  ('Feel good', 'feel good', 'morning'),
  ('Happy', 'happy', 'morning'),
  ('Workout', 'workout', 'morning'),
  ('Indie', 'indie', 'afternoon'),
  ('Retro', 'retro', 'afternoon'),
  ('Road trip', 'road trip', 'afternoon'),
  ('Throwback', '90s', 'afternoon'),
  ('Dance', 'dance', 'evening'),
  ('Party', 'party', 'evening'),
  ('Romance', 'romance', 'evening'),
  ('Unplugged', 'unplugged', 'evening'),
  ('Chill', 'chill', 'night'),
  ('Lo-fi', 'lofi', 'night'),
  ('Rain & Chill', 'rain', 'night'),
  ('Sad songs', 'sad', 'night'),
];

/// Eight of them: two that suit the time of day, then any others.
List<(String, String, String)> _themesFor(int hour) {
  final now = hour < 5 || hour >= 21
      ? 'night'
      : hour < 12
      ? 'morning'
      : hour < 17
      ? 'afternoon'
      : 'evening';
  final all = dealt(_themes, (theme) => theme.$2);
  return {...all.where((theme) => theme.$3 == now).take(2), ...all}.take(8).toList();
}

/// The albums that these songs are from, each once.
List<Album> albumsOf(List<Track> tracks) {
  final albums = <String, Album>{};
  for (final track in tracks) {
    final album = track.album, id = album?.id ?? '';
    if (id.isEmpty) continue;
    albums[id] ??= Album({
      ...album!.json,
      'title': album.title.isEmpty ? track.title : album.title,
      'artwork': album.artwork ?? track.artwork,
      'artist': track.artists.firstOrNull,
    });
  }
  return albums.values.toList();
}

/// An artist you play, with the cover of one of the songs and who else is on them.
class Favourite {
  Favourite(this.artist, this.cover);
  final Artist artist;
  final String? cover;
  final others = <String>{};
  int songs = 0;
}

/// Who sings these songs, the ones with the most first.
List<Favourite> favourites(List<Track> tracks) {
  final all = <String, Favourite>{};
  for (final track in tracks) {
    if (track.artists case [final main, ...final rest] when main.id != null && main.id != 'unknown-artist') {
      (all[main.id!] ??= Favourite(main, track.artwork))
        ..songs += 1
        ..others.addAll([for (final other in rest) other.name]);
    }
  }
  return all.values.toList()..sort((a, b) => b.songs - a.songs);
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
        const WrappedLink(),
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

/// One tap to say how you feel. It steers the row below for a few hours, and another tap takes it back.
class _Moods extends ConsumerStatefulWidget {
  const _Moods();

  static const all = {
    'chill': [Color(0xff2563eb), Color(0xff312e81)],
    'focus': [Color(0xff059669), Color(0xff134e4a)],
    'workout': [Color(0xffea580c), Color(0xff7f1d1d)],
    'party': [Color(0xff9333ea), Color(0xff831843)],
    'sleep': [Color(0xff334155), Color(0xff09090b)],
    'romance': [Color(0xffe11d48), Color(0xff4c0519)],
  };

  @override
  ConsumerState<_Moods> createState() => _MoodsState();
}

class _MoodsState extends ConsumerState<_Moods> {
  static const _path = '/user/mood';

  /// What you just tapped counts before the backend has it.
  ({String? mood})? _tapped;
  bool _busy = false;

  Future<void> _choose(String? mood) async {
    final before = _tapped;
    setState(() {
      _tapped = (mood: mood);
      _busy = true;
    });
    try {
      await (mood == null ? api.delete(_path) : api.post(_path, {'mood': mood}));
      container
        ..invalidate(remote(_path))
        ..invalidate(remote(recommended));
    } on ApiError {
      _tapped = before;
      toast("Couldn't save your mood. Try again.", kind: Tone.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final saved = (ref.watch(remote(_path)).value as Json?)?['mood'];
    final chosen = _tapped == null ? saved : _tapped!.mood;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 10,
      children: [
        Semantics(
          header: true,
          child: Text(
            'How are you feeling?',
            style: text(14, weight: FontWeight.w600, color: neutral300),
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          child: Row(
            spacing: 8,
            children: [
              for (final MapEntry(key: mood, value: colors) in _Moods.all.entries)
                Choice(
                  capitalized(mood),
                  chosen: mood == chosen,
                  colors: colors,
                  onTap: _busy ? null : () => _choose(mood == chosen ? null : mood),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Songs picked for you, and why these.
class _Picks extends StatelessWidget {
  const _Picks(this.shown);

  /// Songs that the page shows already.
  final Set<String> shown;

  @override
  Widget build(BuildContext context) => Consumer(
    builder: (context, ref, _) {
      final answer = ref.watch(remote(recommended)).value as Json?, basis = answer?['basis'];
      final mood = basis == 'mood' ? answer!['mood'] : null;
      final title = mood == null ? 'More of what you like' : 'For your $mood mood';
      // Picks from your listening come with the best first.
      final all = Track.list(answer?['tracks']), picks = basis == 'history' ? all : dealt(all, (t) => t.id);
      final fresh = picks.where((t) => !shown.contains(t.id)).take(12);
      return Section(
        title,
        subtitle: switch (basis) {
          'mood' => 'Picked for how you feel right now, in your languages',
          'history' => 'Inspired by your listening history',
          'taste' => 'Picked to match your favourite genres',
          'language' => 'Fresh picks in your preferred languages',
          _ => 'Popular picks to get you started. Tune your taste in Settings',
        },
        child: Fetch(
          recommended,
          what: 'your recommendations',
          bones: const CardBones(),
          builder: (_) => fresh.isEmpty
              ? const Blank('No items available at this time.')
              : Shelf(
                  children: [
                    for (final track in fresh) SongCard(track, onPlay: (t) => player.playFrom(title, t, picks)),
                  ],
                ),
        ),
      );
    },
  );
}

/// Ten of these playlists. With one or two the row would look broken, so then it stays away.
class _Playlists extends ConsumerWidget {
  const _Playlists(this.title, this.path);
  final String title, path;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final answer = ref.watch(remote(path));
    final playlists = dealt(Playlist.list(answer.value), (p) => p.id).take(10);
    if (answer.hasValue && playlists.length < 3) return const SizedBox.shrink();
    return Section(
      title,
      child: Fetch(
        path,
        what: title.toLowerCase(),
        bones: const CardBones(),
        builder: (_) => Shelf(
          children: [
            for (final playlist in playlists)
              _PlayLater(
                playlist.title,
                page: playlistPath(playlist.id),
                load: () async => Playlist(await api.get(playlistPath(playlist.id)) as Json).tracks,
                card: (button, _) => MediaCard.playlist(playlist, corners: [button]),
              ),
          ],
        ),
      ),
    );
  }
}

/// Plays an artist's best known songs, in another order at every start of the app.
class _ArtistMix extends StatelessWidget {
  const _ArtistMix(this.artist, this.cover, {required this.title, required this.line, required this.badge});
  final Artist artist;
  final String? cover;
  final String title, line, badge;

  @override
  Widget build(BuildContext context) => _PlayLater(
    title,
    page: '/artists/${artist.id}',
    load: () async => dealt(Track.list(await api.get('/artists/${artist.id}/top-tracks')), (t) => t.id),
    card: (button, play) => MediaCard(
      title: title,
      subtitle: line,
      image: cover,
      icon: LucideIcons.radio,
      label: 'Play $title, $line',
      onTap: play,
      corners: [
        Align(
          alignment: Alignment.topLeft,
          child: Container(
            margin: const EdgeInsets.all(8),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(color: const Color(0xb3000000), borderRadius: BorderRadius.circular(4)),
            child: ExcludeSemantics(
              child: Text(badge, style: text(10, weight: FontWeight.w700)),
            ),
          ),
        ),
        ExcludeSemantics(child: button),
      ],
    ),
  );
}

/// A card that plays songs which have to be fetched first.
class _PlayLater extends StatefulWidget {
  const _PlayLater(this.title, {required this.page, required this.load, required this.card});

  /// What plays.
  final String title;

  /// Where to go when there is nothing to play.
  final String page;
  final Future<List<Track>> Function() load;
  final Widget Function(Widget button, VoidCallback play) card;

  @override
  State<_PlayLater> createState() => _PlayLaterState();
}

class _PlayLaterState extends State<_PlayLater> {
  bool _busy = false;

  Future<void> _play() async {
    if (_busy) return;
    if (player.queue.source == widget.title && player.current != null) return player.toggle();
    setState(() => _busy = true);
    try {
      final tracks = await widget.load();
      tracks.isEmpty ? open(widget.page) : player.playFrom(widget.title, tracks.first, tracks);
    } on ApiError catch (e) {
      toast(e.message, kind: Tone.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => widget.card(
    Align(
      alignment: Alignment.bottomRight,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: ListenableBuilder(
          listenable: player,
          builder: (context, _) {
            final playing = player.playing && player.queue.source == widget.title;
            return PlayDisc(
              playing: playing,
              busy: _busy,
              label: '${playing ? 'Pause' : 'Play'} ${widget.title}',
              onTap: _play,
            );
          },
        ),
      ),
    ),
    _play,
  );
}
