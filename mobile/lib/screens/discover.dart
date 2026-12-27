import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets/basics.dart';
import '../widgets/head.dart';
import '../widgets/media.dart';

/// What suits you, from the backend's own suggestions.
class DiscoverScreen extends ConsumerWidget {
  const DiscoverScreen({super.key});

  static const _all = '/recommendations';

  @override
  Widget build(BuildContext context, WidgetRef ref) => Screen(
    onRefresh: () {
      ref.invalidate(remote);
      return ref.refresh(remote(_all).future);
    },
    slivers: [
      box(
        const PageTitle(
          'Discover',
          subtitle: 'Explore personalized mixtapes, fresh album drops, and emerging artists chosen for you.',
        ),
      ),
      sections([
        const DiscoverWeekly(),
        if (api.loggedIn) ...[
          _part(
            'Recommended Songs',
            'Tracks tailored to your listening habits and favourite genres',
            '$_all/songs',
            'tracks',
            "We're still learning your taste. Listen to a few tracks to receive personalized song recommendations.",
          ),
          _part(
            'Recommended Albums',
            'Albums from artists you follow and related sounds',
            '$_all/albums',
            'albums',
            'No album recommendations yet. Try exploring categories or following artists.',
          ),
          _part(
            'Recommended Artists',
            'Artists similar to the music you enjoy most',
            '$_all/artists',
            'artists',
            'No artist recommendations yet. Start playing music to discover similar artists.',
          ),
        ],
        for (final part in jsonList(ref.watch(remote(_all)).value))
          if (jsonList(part['items']).isNotEmpty)
            Section(
              '${part['title']}',
              subtitle: part['subtitle'] as String?,
              child: _items('${part['title']}', part['type'], part['items']),
            ),
      ]),
    ],
  );

  static Widget _part(String title, String line, String path, String type, String nothing) => Section(
    title,
    subtitle: line,
    child: Fetch(
      path,
      what: title.toLowerCase(),
      bones: type == 'tracks' ? const SongBones(6) : const CardBones(),
      builder: (data) => jsonList(data).isEmpty ? Blank(nothing) : _items(title, type, data),
    ),
  );

  static Widget _items(String title, Object? type, Object? items) => switch (type) {
    'tracks' => () {
      final tracks = Track.list(items);
      return Column(
        spacing: 4,
        children: [
          for (final (i, track) in tracks.take(10).indexed)
            SongRow(track, index: i, onPlay: (t) => player.playFrom(title, t, tracks)),
        ],
      );
    }(),
    'albums' => Shelf(children: [for (final album in Album.list(items).take(12)) MediaCard.album(album)]),
    'artists' => Shelf(children: [for (final artist in Artist.list(items).take(12)) MediaCard.artist(artist)]),
    _ => Pairs([for (final genre in jsonList(items).take(8)) GenreCard(genre)], gap: 12),
  };
}

/// Your mixtape of the week, on Home and on Discover.
class DiscoverWeekly extends StatelessWidget {
  const DiscoverWeekly({super.key});

  static const _name = 'Discover Weekly';

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(24),
      border: Border.all(color: const Color(0x1affffff)),
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [brand950, neutral900, Colors.black],
      ),
    ),
    child: !api.loggedIn
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              const Align(
                alignment: Alignment.centerLeft,
                child: Chipped('Personalized Mixtape', icon: LucideIcons.sparkles, color: brand400),
              ),
              Text('Unlock Your Discover Weekly', style: display(24)),
              Text(
                'Log in to get a fresh 30-track mixtape generated from your unique listening preferences, updated '
                'regularly.',
                style: text(13, color: neutral300),
              ),
              Pill('Log in', icon: LucideIcons.logIn, onTap: () => askToLogIn('/discover')),
            ],
          )
        : Fetch('/recommendations/discover', what: 'your mixtape', bones: const SongBones(4), builder: _mixtape),
  );

  Widget _mixtape(Object? data) {
    final tracks = Track.list(data);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        Row(
          spacing: 16,
          children: [
            Cover(tracks.firstOrNull?.artwork, size: 104, radius: 12, icon: LucideIcons.disc3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 6,
                children: [
                  const Chipped('Weekly Discovery', icon: LucideIcons.sparkles, color: brand400),
                  Semantics(header: true, child: Text(_name, style: display(24))),
                  if (tracks.isNotEmpty)
                    Text(
                      '${pluralize(tracks.length, 'track')} • ${formatTotal(tracks)}',
                      style: text(12, color: neutral400),
                    ),
                ],
              ),
            ),
          ],
        ),
        Text(
          tracks.isEmpty
              ? 'We’re still learning your taste. Play a few tracks from Home or Search to help generate your '
                    'Discover Weekly mixtape.'
              : 'Your personalized mixtape of new sounds, fresh releases, and hidden gems tailored to your taste '
                    'profile.',
          style: text(13, color: neutral300),
        ),
        if (tracks.isNotEmpty) ...[
          ListenableBuilder(
            listenable: player,
            builder: (_, _) {
              final playing = isPlayingFrom(_name, tracks);
              return Pill(
                playing ? 'Pause' : 'Play All',
                spoken: '${playing ? 'Pause' : 'Play'} $_name',
                icon: playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                buzz: true,
                onTap: () => playAll(_name, tracks),
              );
            },
          ),
          for (final track in tracks.take(3)) SongRow(track, onPlay: (t) => player.playFrom(_name, t, tracks)),
        ],
      ],
    );
  }
}

const _genres = '/music/categories';

/// A genre or a language, in its colours.
class GenreCard extends StatelessWidget {
  const GenreCard(this.genre, {super.key});
  final Json genre;

  @override
  Widget build(BuildContext context) {
    // "from-[#4720ca] to-[#0b0b0f]"
    final colors = [
      for (final hex in RegExp('#([0-9a-fA-F]{6})').allMatches('${genre['gradient']}'))
        Color(0xff000000 | int.parse(hex[1]!, radix: 16)),
    ];
    return Tap(
      label: '${genre['name']}',
      onTap: () => open('/browse?genre=${Uri.encodeComponent('${genre['slug'] ?? genre['id']}')}'),
      child: Container(
        constraints: const BoxConstraints(minHeight: 104),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0x0dffffff)),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: colors.length > 1 ? colors : const [neutral800, neutral950],
          ),
        ),
        child: Stack(
          children: [
            Positioned(
              right: -10,
              bottom: -10,
              child: Transform.rotate(
                angle: .4,
                child: Cover((genre['coverUrl'] ?? genre['cover']) as String?, size: 64, icon: LucideIcons.compass),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 44, 12),
              child: Text('${genre['name']}', style: display(16)),
            ),
          ],
        ),
      ),
    );
  }
}

/// All genres, as a part of a page.
class Genres extends StatelessWidget {
  const Genres({super.key});

  @override
  Widget build(BuildContext context) => Fetch(
    _genres,
    what: 'genres',
    bones: const CardBones(),
    builder: (data) => jsonList(data).isEmpty
        ? const Blank('No categories available.')
        : Pairs([for (final genre in jsonList(data)) GenreCard(genre)], gap: 12),
  );
}

class BrowseScreen extends ConsumerWidget {
  const BrowseScreen({super.key});

  static const _albums = '/music/albums?page=1';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final answer = ref.watch(remote(_albums)), albums = Album.list(answer.value);
    return Screen(
      onRefresh: () {
        ref.invalidate(remote(_genres));
        return ref.refresh(remote(_albums).future);
      },
      slivers: [
        box(
          const PageTitle(
            'Browse',
            subtitle: 'Explore the latest albums, new releases, and curated genres from our catalog.',
          ),
        ),
        box(top: 28, const Section('Genres & Moods', child: Genres())),
        box(
          top: 36,
          Section(
            'Featured & New Releases',
            subtitle: albums.isEmpty ? null : pluralize(albums.length, 'release'),
            child: albums.isNotEmpty
                ? const SizedBox.shrink()
                : answer.show(
                    what: 'new releases',
                    bones: const CardBones(),
                    retry: () => ref.invalidate(remote(_albums)),
                    builder: (_) => const Blank('No catalog releases found at this moment.'),
                  ),
          ),
        ),
        CardGrid(count: albums.length, card: (i) => MediaCard.album(albums[i])),
      ],
    );
  }
}

/// The songs of one genre.
class GenreScreen extends ConsumerWidget {
  const GenreScreen(this.genre, {super.key});
  final String genre;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final path = '/music/trending?languages=${Uri.encodeQueryComponent(genre)}';
    final answer = ref.watch(remote(path)), tracks = Track.list(answer.value);
    final known = jsonList(ref.watch(remote(_genres)).value).where((g) => (g['slug'] ?? g['id']) == genre);
    final title = '${known.firstOrNull?['name'] ?? capitalized(genre)}';
    return Screen(
      onRefresh: () => ref.refresh(remote(path).future),
      slivers: [
        box(
          PageTitle(
            title,
            subtitle: tracks.isEmpty ? null : pluralize(tracks.length, 'track'),
            trailing: tracks.isEmpty ? null : PlayAll(source: title, tracks: tracks, label: 'Play $title', size: 48),
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 24)),
        if (tracks.isEmpty)
          box(
            answer.show(
              what: title,
              bones: const SongBones(8),
              retry: () => ref.invalidate(remote(path)),
              builder: (_) => const Blank('No tracks found for this genre right now.'),
            ),
          )
        else
          songList(tracks, (track) => player.playFrom(title, track, tracks), numbered: false),
      ],
    );
  }
}
