import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../app.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets/basics.dart';
import '../widgets/media.dart';

/// Something you opened from the results: {type, id, title, subtitle, image, track}, as the website keeps it.
typedef Recent = Json;

const _types = {'song': 'Song', 'artist': 'Artist', 'album': 'Album', 'playlist': 'Playlist'};

/// The last twelve you opened, newest first.
List<Recent> addRecent(List<Recent> recents, Recent item) => [
  item,
  for (final r in recents)
    if (r['type'] != item['type'] || '${r['id']}' != '${item['id']}') r,
].take(12).toList();

class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  late final _input = TextEditingController(text: lastSearch);
  final _focus = FocusNode();
  final _scroll = ScrollController();
  Timer? _pause;
  String _query = lastSearch;
  String _filter = 'All';

  /// The last results, and the query they are for. They stay until the next ones are in.
  (String, Json)? _shown;

  List<Recent> _recents = jsonList(store.read('searches')['items']);

  @override
  void dispose() {
    _pause?.cancel();
    _input.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _typed(String value) {
    setState(() {}); // For the spinner and the X.
    _pause?.cancel();
    _pause = Timer(const Duration(milliseconds: 300), () => _search(value.trim()));
  }

  void _search(String query) {
    _pause?.cancel();
    if (query == _query) return;
    setState(() {
      _query = lastSearch = query;
      _filter = 'All';
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _clear() {
    _input.clear();
    _search('');
    _focus.requestFocus();
  }

  void _setRecents(List<Recent> recents) {
    setState(() => _recents = recents);
    unawaited(store.write('searches', {'items': recents}));
  }

  void _remember(String type, String? id, String title, String subtitle, String? image, [Track? track]) => _setRecents(
    addRecent(_recents, {
      'type': type,
      'id': id,
      'title': title,
      'subtitle': subtitle,
      'image': image,
      'track': ?track,
    }),
  );

  /// Only the song you picked: the other results aren't a playlist.
  void _play(Track track) {
    player.playFrom('"$_query" in Search', track, [track]);
    _remember('song', track.id, track.title, track.artistNames, track.artwork, track);
  }

  void _openRecent(Recent item) {
    _setRecents(addRecent(_recents, item));
    if (item['type'] != 'song') return open('/${item['type']}s/${Uri.encodeComponent('${item['id']}')}');
    if (item['track'] is Json) {
      playOrPause(Track(item['track'] as Json), (track) => player.playFrom('', track, [track]));
    }
  }

  @override
  Widget build(BuildContext context) {
    final path = '/search?q=${Uri.encodeQueryComponent(_query)}';
    final answer = _query.isEmpty ? null : ref.watch(remote(path));
    if (answer case AsyncData(:final Json value)) _shown = (_query, value);
    final typing = _input.text.trim() != _query;
    return Screen(
      controller: _scroll,
      slivers: [
        box(
          Semantics(
            header: true,
            child: Text('Search', style: display(24, weight: FontWeight.w800)),
          ),
        ),
        box(top: 16, _field(searching: typing || (answer?.isLoading ?? false))),
        if (_query.isEmpty)
          ..._recentSearches()
        else ...[
          if (api.loggedIn && _query.split(RegExp(r'\s+')).length >= 3)
            box(top: 24, LyricSearch(_query, key: ValueKey(_query))),
          if (answer!.hasError && !answer.isLoading)
            box(
              top: 24,
              Problem(
                title: 'Search request failed',
                message: '${answer.error}',
                retry: 'Retry Search',
                onRetry: () => ref.invalidate(remote(path)),
              ),
            )
          else if (_shown == null)
            box(top: 24, const _Bones())
          else
            ..._results(_shown!.$1, _shown!.$2),
        ],
      ],
    );
  }

  Widget _field({required bool searching}) => Semantics(
    label: 'Search songs, artists, albums, or playlists',
    child: TextField(
      controller: _input,
      focusNode: _focus,
      onChanged: _typed,
      onSubmitted: (value) => _search(value.trim()),
      textInputAction: TextInputAction.search,
      autocorrect: false,
      style: text(16),
      decoration: InputDecoration(
        hintText: 'What do you want to play?',
        hintStyle: text(16, color: neutral400),
        prefixIcon: searching
            ? Semantics(
                label: 'Searching',
                child: const Center(widthFactor: 1, child: Spinner(size: 18, color: brand400)),
              )
            : const Icon(LucideIcons.search, size: 20, color: neutral400),
        suffixIcon: _input.text.isEmpty
            ? null
            : IconTap(LucideIcons.x, label: 'Clear search input', size: 18, onTap: _clear),
        enabledBorder: _border(neutral800),
        focusedBorder: _border(brand400),
      ),
    ),
  );

  static OutlineInputBorder _border(Color color) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(99),
    borderSide: BorderSide(color: color),
  );

  // ------ Before you search ------

  List<Widget> _recentSearches() => [
    if (_recents.isEmpty)
      box(top: 24, const Blank('Find songs, artists, albums and playlists.', icon: LucideIcons.search))
    else ...[
      box(
        top: 24,
        Row(
          children: [
            Expanded(
              child: Semantics(header: true, child: Text('Recent searches', style: display(18))),
            ),
            Tap(
              onTap: () => _setRecents([]),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
                child: Text(
                  'Clear all',
                  style: text(12, weight: FontWeight.w600, color: neutral400),
                ),
              ),
            ),
          ],
        ),
      ),
      SliverList.builder(itemCount: _recents.length, itemBuilder: (_, i) => _recent(_recents[i])),
    ],
  ];

  Widget _recent(Recent item) {
    final type = item['type'] as String, title = '${item['title']}';
    final line = type == 'song' || type == 'album' ? '${_types[type]} • ${item['subtitle']}' : '${_types[type]}';
    return Row(
      children: [
        Expanded(
          child: Tap(
            onTap: () => _openRecent(item),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                spacing: 12,
                children: [
                  Cover(item['image'] as String?, size: 48, round: type == 'artist'),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text(14, weight: FontWeight.w600),
                        ),
                        Text(
                          line,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text(12, color: neutral400),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        IconTap(
          LucideIcons.x,
          label: 'Remove $title from recent searches',
          size: 16,
          onTap: () => _setRecents([
            for (final r in _recents)
              if (!identical(r, item)) r,
          ]),
        ),
      ],
    );
  }

  // ------ Results ------

  List<Widget> _results(String query, Json found) {
    final songs = Track.list(found['tracks']);
    final artists = Artist.list(found['artists']);
    final albums = Album.list(found['albums']);
    final playlists = Playlist.list(found['playlists']);
    final cards = {
      'Artists': [for (final a in artists) _artist(a)],
      'Albums': [for (final a in albums) _album(a)],
      'Playlists': [for (final p in playlists) _playlist(p)],
    };
    final top = found['top'];
    if (songs.isEmpty && cards.values.every((c) => c.isEmpty) && top is! Json) {
      return [
        box(
          top: 24,
          Blank(
            'Please check your spelling or try searching for another artist, song, album, or playlist.',
            title: 'No results found for “$query”',
            icon: LucideIcons.searchX,
            action: GhostPill('Clear Search', onTap: _clear),
          ),
        ),
      ];
    }
    final filters = [
      'All',
      if (songs.isNotEmpty) 'Songs',
      for (final c in cards.entries)
        if (c.value.isNotEmpty) c.key,
    ];
    // Newer results may have none of what you filtered for.
    final filter = filters.contains(_filter) ? _filter : 'All';
    return [
      box(top: 20, _chips(filters, filter)),
      if (filter == 'Songs')
        SliverPadding(padding: const EdgeInsets.only(top: 20), sliver: songList(songs, _play))
      else if (filter != 'All')
        SliverPadding(
          padding: const EdgeInsets.only(top: 20),
          sliver: CardGrid(count: cards[filter]!.length, card: (i) => cards[filter]![i]),
        )
      else ...[
        if (top is Json && (top['type'] != 'song' || top['track'] is Json))
          box(top: 24, Section('Top result', child: _top(top))),
        if (songs.isNotEmpty)
          box(
            top: 28,
            Section(
              'Songs',
              child: Column(spacing: 4, children: [for (final track in songs.take(4)) SongRow(track, onPlay: _play)]),
            ),
          ),
        for (final MapEntry(key: name, value: list) in cards.entries)
          if (list.isNotEmpty) box(top: 28, Section(name, child: Shelf(children: list))),
      ],
    ];
  }

  Widget _chips(List<String> filters, String chosen) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    clipBehavior: Clip.none,
    child: Row(
      spacing: 8,
      children: [
        for (final filter in filters)
          Tap(
            label: filter,
            selected: filter == chosen,
            onTap: () => setState(() => _filter = filter),
            child: Container(
              constraints: const BoxConstraints(minHeight: 40),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: filter == chosen ? brand500 : const Color(0x12ffffff),
                borderRadius: BorderRadius.circular(99),
              ),
              child: Text(
                filter,
                style: text(14, weight: FontWeight.w600, color: filter == chosen ? Colors.black : Colors.white),
              ),
            ),
          ),
      ],
    ),
  );

  Widget _artist(Artist a) => MediaCard.artist(
    a,
    onTap: () {
      _remember('artist', a.id, a.name, 'Artist', a.image);
      open('/artists/${a.id}');
    },
  );

  Widget _album(Album a) => MediaCard.album(
    a,
    onTap: () {
      _remember('album', a.id, a.title, a.artist?.name ?? 'Album', a.artwork);
      open('/albums/${a.id}');
    },
  );

  Widget _playlist(Playlist p) => MediaCard.playlist(
    p,
    onTap: () {
      _remember('playlist', p.id, p.title, 'Playlist', p.cover);
      open('/playlists/${Uri.encodeComponent(p.id)}');
    },
  );

  Widget _top(Json top) {
    final type = '${top['type']}', title = '${top['title']}', subtitle = '${top['subtitle'] ?? ''}';
    final image = top['image'] as String?;
    final kind = _types[type] ?? '';
    final track = type == 'song' ? Track(top['track'] as Json) : null;
    void go() {
      if (track != null) return playOrPause(track, _play);
      _remember(type, '${top['id']}', title, kind, image);
      open('/${type}s/${Uri.encodeComponent('${top['id']}')}');
    }

    return ListenableBuilder(
      listenable: player,
      builder: (context, _) {
        final playing = track != null && player.playing && player.current?.id == track.id;
        return Tap(
          label: track == null ? '$title, $kind' : '${playing ? 'Pause' : 'Play'} $title',
          onTap: go,
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(color: const Color(0x0fffffff), borderRadius: BorderRadius.circular(12)),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Cover(image, size: 96, radius: 8, round: type == 'artist'),
                      const SizedBox(height: 16),
                      Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: display(24)),
                      const SizedBox(height: 8),
                      Row(
                        spacing: 8,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                            decoration: BoxDecoration(color: Colors.black38, borderRadius: BorderRadius.circular(99)),
                            child: Text(kind, style: text(12, weight: FontWeight.w600)),
                          ),
                          if (subtitle.isNotEmpty && subtitle.toLowerCase() != kind.toLowerCase())
                            Expanded(
                              child: Text(
                                subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: text(14, color: neutral400),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Container(
                  width: 48,
                  height: 48,
                  decoration: const BoxDecoration(color: brand500, shape: BoxShape.circle),
                  child: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded, size: 28, color: Colors.black),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Bones extends StatelessWidget {
  const _Bones();

  @override
  Widget build(BuildContext context) => const Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 24,
    children: [
      Pulse(child: Bone(width: double.infinity, height: 180, radius: 12)),
      SongBones(4),
    ],
  );
}

/// Finds a song by a line you remember. An AI helper does that, so only when asked.
class LyricSearch extends StatefulWidget {
  const LyricSearch(this.words, {super.key});
  final String words;

  @override
  State<LyricSearch> createState() => _LyricSearchState();
}

class _LyricSearchState extends State<LyricSearch> {
  Future<List<Track>>? _found;

  void _look() => setState(() {
    // It may fail before the next frame listens. The error is shown below.
    _found = api.get('/music/lyrics-search', {'q': widget.words}).then(Track.list)..ignore();
  });

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _found,
    builder: (context, found) {
      if (_found == null) {
        return Align(
          alignment: Alignment.centerLeft,
          child: GhostPill('Find songs with these lyrics', icon: LucideIcons.micVocal, size: 13, onTap: _look),
        );
      }
      final error = found.error;
      return Section(
        'Songs with these lyrics',
        child: found.connectionState != ConnectionState.done
            ? Row(
                spacing: 10,
                children: [
                  const Spinner(color: brand400),
                  Text('Looking for the song…', style: text(14, color: neutral400)),
                ],
              )
            : error != null
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 12,
                children: [
                  Text(
                    error is ApiError && error.status == 503
                        ? 'The lyrics helper is busy. Try again in a minute.'
                        : "Couldn't search the lyrics right now.",
                    style: text(14, color: neutral400),
                  ),
                  GhostPill('Try again', onTap: _look),
                ],
              )
            : found.data!.isEmpty
            ? Text('No song found for those words. Try another line from it.', style: text(14, color: neutral400))
            : Column(
                spacing: 4,
                children: [
                  for (final track in found.data!)
                    SongRow(track, onPlay: (t) => player.playFrom('Songs with these lyrics', t, [t])),
                ],
              ),
      );
    },
  );
}
