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

class ArtistScreen extends ConsumerStatefulWidget {
  const ArtistScreen(this.id, {super.key});
  final String id;

  @override
  ConsumerState<ArtistScreen> createState() => _ArtistScreenState();
}

class _ArtistScreenState extends ConsumerState<ArtistScreen> {
  late final _path = '/artists/${Uri.encodeComponent(widget.id)}';
  bool _allSongs = false, _busy = false;

  /// What you just tapped, until the backend's own answer says the same.
  bool? _following;

  Future<void> _follow({required bool follow}) async {
    if (!api.loggedIn) return askToLogIn();
    setState(() => _busy = true);
    try {
      await (follow ? api.post('$_path/follow') : api.delete('$_path/follow'));
      _following = follow;
      container.invalidate(remote(_path));
    } on ApiError catch (e) {
      toast(e.message, kind: Tone.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final answer = ref.watch(remote(_path));
    final artist = answer.value is Json ? Artist(answer.value as Json) : null;
    if (artist == null && problemWith(answer.error) == 404) {
      return Screen(
        slivers: [
          box(
            Missing(
              icon: LucideIcons.music2,
              title: 'Artist Not Found',
              message:
                  "The artist profile you are looking for doesn't exist or could not be located in our music catalog.",
              actions: [
                Pill('Search Artists', icon: LucideIcons.search, onTap: () => router.go('/search')),
                GhostPill(
                  'Go to Home',
                  icon: LucideIcons.arrowLeft,
                  size: 14,
                  height: 44,
                  onTap: () => router.go('/home'),
                ),
              ],
            ),
          ),
        ],
      );
    }
    if (artist == null) {
      return Screen(
        slivers: [
          box(
            answer.isLoading
                ? const PageBones(round: true, rows: SongBones(5))
                : Problem(
                    full: true,
                    title: 'Failed to Load Artist',
                    message: '${answer.error ?? 'A network error occurred while loading this artist profile.'}',
                    onRetry: () => ref.invalidate(remote(_path)),
                  ),
          ),
        ],
      );
    }
    final songs = Track.list(ref.watch(remote('$_path/top-tracks')).value);
    return Screen(
      onRefresh: () async {
        for (final part in ['/top-tracks', '/albums', '/related']) {
          ref.invalidate(remote('$_path$part'));
        }
        return ref.refresh(remote(_path).future);
      },
      slivers: [
        box(_head(artist, songs)),
        box(
          top: 36,
          Section(
            'Popular Tracks',
            trailing: songs.length <= 5
                ? null
                : Tap(
                    onTap: () => setState(() => _allSongs = !_allSongs),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 12, 0, 4),
                      child: Text(
                        _allSongs ? 'Show less' : 'See all ${songs.length}',
                        style: text(12, weight: FontWeight.w600, color: neutral400),
                      ),
                    ),
                  ),
            child: Fetch(
              '$_path/top-tracks',
              what: 'popular tracks',
              bones: const SongBones(5),
              builder: (_) => songs.isEmpty
                  ? const Blank('No top tracks found for this artist.', icon: LucideIcons.music2)
                  : Column(
                      spacing: 4,
                      children: [
                        for (final (i, track) in songs.take(_allSongs ? songs.length : 5).indexed)
                          SongRow(track, index: i, onPlay: (t) => player.playFrom(artist.name, t, songs)),
                      ],
                    ),
            ),
          ),
        ),
        box(
          top: 36,
          Fetch(
            '$_path/albums',
            what: 'discography',
            bones: const Section('Discography', child: CardBones()),
            builder: (data) {
              final albums = Album.list(data);
              return Section(
                'Discography',
                subtitle: albums.isEmpty ? null : pluralize(albums.length, 'release'),
                child: albums.isEmpty
                    ? const Blank('No albums or singles found for this artist.', icon: LucideIcons.disc3)
                    : Shelf(children: [for (final album in albums) MediaCard.album(album)]),
              );
            },
          ),
        ),
        box(
          top: 36,
          Section(
            'Fans Also Like',
            child: Fetch(
              '$_path/related',
              what: 'similar artists',
              bones: const CardBones(),
              builder: (data) {
                final artists = [
                  for (final a in Artist.list(data))
                    if (a.id != null) a,
                ];
                return artists.isEmpty
                    ? const Blank('No similar artists found.', icon: LucideIcons.user)
                    : Shelf(children: [for (final a in artists) MediaCard.artist(a)]);
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _head(Artist artist, List<Track> songs) {
    final following = _following ?? artist.isFollowing;
    return PageHead(
      picture: Cover(artist.image, size: 160, round: true, icon: LucideIcons.user),
      glow: artist.image,
      badges: [
        artist.isVerified
            ? const Chipped('Verified Artist', icon: LucideIcons.badgeCheck, color: info400)
            : const Chipped('Artist Profile'),
      ],
      title: artist.name,
      lines: [
        if (artist.followers > 0) Fact('${formatNumber(artist.followers)} followers'),
        for (final genre in artist.genres.take(3)) Fact(genre, color: neutral400),
      ],
      actions: [
        ListenableBuilder(
          listenable: player,
          builder: (context, _) {
            final playing = isPlayingFrom(artist.name, songs);
            return Pill(
              playing ? 'Pause' : 'Play',
              spoken: playing ? 'Pause' : 'Play all top tracks',
              icon: playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
              height: 48,
              buzz: true,
              onTap: songs.isEmpty ? null : () => playAll(artist.name, songs),
            );
          },
        ),
        GhostPill(
          following ? 'Following' : 'Follow',
          spoken: '${following ? 'Unfollow' : 'Follow'} ${artist.name}',
          icon: following ? LucideIcons.userCheck : LucideIcons.userPlus,
          size: 14,
          height: 48,
          busy: _busy,
          onTap: () => _follow(follow: !following),
        ),
        IconTap(
          LucideIcons.info,
          label: 'Artist Information and Biography',
          area: 48,
          color: Colors.white,
          fill: const Color(0x14ffffff),
          onTap: () => _about(artist),
        ),
        IconTap(
          LucideIcons.share2,
          label: 'Share artist',
          area: 48,
          color: Colors.white,
          fill: const Color(0x14ffffff),
          // The website's page has the same path as the backend's.
          onTap: () => shareLink('Listen to ${artist.name} on MUSIFY', '$website$_path'),
        ),
      ],
    );
  }

  void _about(Artist artist) => showSheet<void>(context, [
    Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            spacing: 14,
            children: [
              Cover(artist.image, size: 64, round: true, icon: LucideIcons.user),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(artist.name, style: display(20)),
                    Text(
                      artist.isVerified ? 'Verified Musify Artist' : 'Artist Profile',
                      style: text(12, color: neutral400),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Row(
            spacing: 12,
            children: [
              for (final (label, value) in [
                ('Followers', withCommas(artist.followers)),
                ('Primary Genre', artist.genres.firstOrNull ?? 'Music'),
              ])
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(color: const Color(0x0affffff), borderRadius: BorderRadius.circular(12)),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(label, style: text(12, color: neutral400)),
                        Text(value, style: text(16, weight: FontWeight.w700)),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 20),
          Text('Biography', style: display(15)),
          const SizedBox(height: 6),
          Text(
            (artist.bio ?? '').trim().isNotEmpty
                ? artist.bio!.trim()
                : 'Official artist profile of ${artist.name} on Musify. Listen to top tracks, latest releases, and albums.',
            style: text(14, color: neutral300, height: 1.6),
          ),
          if (artist.genres.isNotEmpty) ...[
            const SizedBox(height: 20),
            Text('Genres & Styles', style: display(15)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [for (final genre in artist.genres) Chipped(genre)]),
          ],
        ],
      ),
    ),
  ]);
}
