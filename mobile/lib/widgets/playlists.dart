import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../app.dart';
import '../models.dart';
import '../phone.dart';
import '../theme.dart';
import 'basics.dart';
import 'media.dart';

/// Only the owner can change a playlist. The backend checks that too.
bool isMine(Playlist playlist) =>
    api.loggedIn && !playlist.isSoundtrack && playlist.owner != null && playlist.owner == api.user!.username;

/// Every screen that shows this playlist, or the list of them, asks again.
void playlistsChanged([String? id]) {
  container.invalidate(remote('/playlists'));
  if (id != null) container.invalidate(remote(playlistPath(id)));
}

Future<void> _put(Track track, String id, String title) async {
  await api.post('${playlistPath(id)}/tracks', {'trackId': track.id});
  playlistsChanged(id);
  toast('Added "${track.title}" to $title.', kind: Tone.success);
}

void addToPlaylist(BuildContext context, Track track) {
  if (!api.loggedIn) return askToLogIn();
  showSheet<void>(context, [
    SheetHead(LucideIcons.listMusic, 'Add to Playlist', 'Select a playlist for “${track.title}”'),
    SheetRow(
      const Icon(LucideIcons.plus, size: 20, color: brand400),
      'Create New Playlist',
      () => showPlaylistForm(context, track: track),
    ),
    _Choose(track),
  ]);
}

/// Makes a playlist, or changes [playlist]. With [track], the new one starts with that song.
void showPlaylistForm(BuildContext context, {Playlist? playlist, Track? track}) =>
    showSheet<void>(context, [_Details(playlist, track)]);

/// Songs from a playlist in another music app, as a new playlist or [into] one of yours.
void showImport(BuildContext context, {Playlist? into}) => showSheet<void>(context, [_Import(into)]);

void askToDelete(BuildContext context, Playlist playlist) => showSheet<void>(context, [_Delete(playlist)]);

void sharePlaylist(Playlist playlist) => playlist.isPublic
    ? shareLink('Listen to "${playlist.title}" on MUSIFY', '$website${playlistPath(playlist.id)}')
    : toast('This playlist is private. Make it public in Edit details to share it.');

class _Choose extends ConsumerStatefulWidget {
  const _Choose(this.track);
  final Track track;

  @override
  ConsumerState<_Choose> createState() => _ChooseState();
}

class _ChooseState extends ConsumerState<_Choose> with Sending {
  /// The playlist that the song goes into.
  String? _chosen;

  Future<void> _add(Playlist playlist) {
    _chosen = playlist.id;
    return send(() async {
      await _put(widget.track, playlist.id, playlist.title);
      if (mounted) Navigator.pop(context);
    });
  }

  @override
  Widget build(BuildContext context) {
    final answer = ref.watch(remote('/playlists'));
    final playlists = Playlist.list(answer.value).where((p) => !p.isSoundtrack);
    return Column(
      children: [
        if (error case final error?)
          Padding(padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8), child: Notice(error)),
        if (playlists.isEmpty)
          Padding(
            padding: const EdgeInsets.all(24),
            child: answer.isLoading
                ? const Spinner(size: 20, color: brand400)
                : Text(
                    answer.hasError
                        ? 'Your playlists will show here once you’re connected.'
                        : 'No custom playlists found. Create one above!',
                    textAlign: TextAlign.center,
                    style: text(13, color: neutral400),
                  ),
          ),
        for (final playlist in playlists)
          Tap(
            onTap: busy ? null : () => _add(playlist),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              child: Row(
                spacing: 12,
                children: [
                  Cover(playlist.cover, size: 40, icon: LucideIcons.listMusic),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          playlist.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text(14, weight: FontWeight.w500),
                        ),
                        Text(pluralize(playlist.tracksCount ?? 0, 'track'), style: text(12, color: neutral400)),
                      ],
                    ),
                  ),
                  if (busy && _chosen == playlist.id)
                    const Spinner(size: 18, color: brand400)
                  else
                    const Icon(LucideIcons.plus, size: 18, color: neutral400),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _Details extends StatefulWidget {
  const _Details(this.playlist, this.track);
  final Playlist? playlist;
  final Track? track;

  @override
  State<_Details> createState() => _DetailsState();
}

class _DetailsState extends State<_Details> with Sending {
  late final _title = TextEditingController(text: widget.playlist?.title);
  late final _about = TextEditingController(text: widget.playlist?.description);
  late bool _public = widget.playlist?.isPublic ?? true;

  @override
  void dispose() {
    _title.dispose();
    _about.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final old = widget.playlist, track = widget.track, title = _title.text.trim();
    if (title.isEmpty) {
      return setState(() => error = old == null ? 'Playlist title is required' : 'Give your playlist a name.');
    }
    await send(() async {
      final details = {'title': title, 'description': _about.text.trim(), 'isPublic': _public};
      if (old != null) {
        await api.put(playlistPath(old.id), details);
        playlistsChanged(old.id);
        toast('Playlist updated.', kind: Tone.success);
        if (mounted) Navigator.pop(context);
        return;
      }
      final made = Playlist(await api.post('/playlists', details) as Json);
      playlistsChanged();
      if (mounted) Navigator.pop(context);
      if (track == null) {
        toast('"$title" was created.', kind: Tone.success);
        open(playlistPath(made.id));
      } else {
        // The form is gone by now, so a problem has to show by itself.
        await _put(track, made.id, title).catchError((Object e) => toast('$e', kind: Tone.error));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final old = widget.playlist;
    return Column(
      children: [
        old == null
            ? const SheetHead(LucideIcons.music2, 'Create Playlist', 'Add a new collection to your library')
            : const SheetHead(LucideIcons.pencil, 'Edit details', null),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 16,
            children: [
              if (error case final error?) Notice(error),
              Field(
                old == null ? 'Title' : 'Name',
                _title,
                placeholder: 'My awesome playlist',
                max: 100,
                focus: old == null,
                enabled: !busy,
              ),
              Field(
                'Description (optional)',
                _about,
                placeholder: old == null ? 'Give your playlist a mood or description' : 'Add an optional description',
                lines: 3,
                max: 500,
                enabled: !busy,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _public,
                onChanged: busy ? null : (on) => setState(() => _public = on),
                secondary: Icon(
                  _public ? LucideIcons.globe : LucideIcons.lock,
                  size: 20,
                  color: _public ? brand400 : warning400,
                ),
                title: Text(_public ? 'Public' : 'Private', style: text(14, weight: FontWeight.w600)),
                subtitle: Text(
                  _public ? 'Anyone with the link can listen.' : 'Only you can see this playlist.',
                  style: text(12, color: neutral400),
                ),
              ),
              Pill(old == null ? 'Create Playlist' : 'Save', onTap: _save, busy: busy, height: 48),
            ],
          ),
        ),
      ],
    );
  }
}

class _Import extends StatefulWidget {
  const _Import(this.into);
  final Playlist? into;

  @override
  State<_Import> createState() => _ImportState();
}

class _ImportState extends State<_Import> with Sending {
  final _link = TextEditingController();

  /// What came of it, when not every song was found.
  Json? _result;

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    final url = _link.text.trim(), into = widget.into;
    // Which apps work is the backend's call. It explains when one doesn't.
    if (!RegExp(r'^(https?://\S+|spotify:playlist:\S+)$', caseSensitive: false).hasMatch(url)) {
      return setState(() => error = 'Paste a link to a playlist, like https://music.youtube.com/playlist?list=…');
    }
    await send(() async {
      final result = await api.post('/playlists/import/link', {'url': url, 'playlistId': ?into?.id}) as Json;
      final made = Playlist(result['playlist'] as Json), added = result['added'] as int? ?? 0;
      playlistsChanged(made.id);
      final whole = jsonList(result['unmatched']).isEmpty && result['mayHaveMore'] != true && _unseen(result) == 0;
      if (!whole && mounted) return setState(() => _result = result);
      toast(
        !whole
            ? _outcome(result)
            : into == null
            ? 'Imported "${made.title}" with all ${result['total']} songs.'
            : added > 0
            ? 'Added ${pluralize(added, 'song')} to "${into.title}".'
            : 'All of those songs are already in "${into.title}".',
        kind: Tone.success,
      );
      if (!mounted) return;
      Navigator.pop(context);
      if (into == null) open(playlistPath(made.id));
    });
  }

  /// Songs that the other app keeps back from a link.
  static int _unseen(Json result) => (result['missing'] as num? ?? 0).toInt();

  static String _outcome(Json result) {
    final total = result['total'] as int? ?? 0, lost = jsonList(result['unmatched']).length;
    return 'Imported ${total - lost} of $total songs into “${Playlist(result['playlist'] as Json).title}”.';
  }

  @override
  Widget build(BuildContext context) {
    final into = widget.into;
    return Column(
      children: [
        SheetHead(
          LucideIcons.link,
          into == null ? 'Import from a link' : 'Add songs',
          into == null
              ? 'Bring a public playlist from another music app into Musify'
              : 'Import songs into “${into.title}”',
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 16,
            children: _result == null ? _ask() : _report(_result!),
          ),
        ),
      ],
    );
  }

  List<Widget> _ask() => [
    if (error case final error?) Notice(error),
    Field(
      'Playlist link',
      _link,
      placeholder: 'https://music.youtube.com/playlist?list=…',
      note:
          'Works with Spotify, YouTube, YouTube Music, Apple Music, JioSaavn, Deezer and Gaana; the playlist must be '
          'public. Songs are matched to our catalog, which can take a minute.',
      keyboard: TextInputType.url,
      focus: true,
      enabled: !busy,
      onDone: _start,
    ),
    Pill(busy ? 'Matching songs…' : 'Import', onTap: _start, busy: busy, height: 48),
  ];

  List<Widget> _report(Json result) {
    final made = Playlist(result['playlist'] as Json), lost = jsonList(result['unmatched']);
    final unseen = _unseen(result);
    return [
      Notice(_outcome(result), color: brand400),
      if (unseen > 0)
        Notice(
          'That link didn’t show ${pluralize(unseen, 'more song')} from the playlist (links give up to 100, and some '
          'songs aren’t available there). On the website you can add them from screenshots.',
          color: warning400,
        ),
      if (result['mayHaveMore'] == true)
        const Notice(
          'A Spotify link only gives the first 100 songs. To add the rest, open this playlist on the website on a '
          'computer and import the link there again: it shows you how to copy them.',
          color: warning400,
        ),
      if (lost.isNotEmpty) ...[
        Text('Not found (${lost.length})', style: text(14, weight: FontWeight.w600)),
        for (final song in lost)
          Text(
            [song['title'], song['artist']].where((s) => s is String && s.isNotEmpty).join(' · '),
            style: text(13, color: neutral400),
          ),
      ],
      Pill(
        widget.into == null ? 'Open playlist' : 'Done',
        height: 48,
        onTap: () {
          Navigator.pop(context);
          if (widget.into == null) open(playlistPath(made.id));
        },
      ),
    ];
  }
}

class _Delete extends StatefulWidget {
  const _Delete(this.playlist);
  final Playlist playlist;

  @override
  State<_Delete> createState() => _DeleteState();
}

class _DeleteState extends State<_Delete> with Sending {
  Future<void> _delete() => send(() async {
    await api.delete(playlistPath(widget.playlist.id));
    playlistsChanged();
    toast('"${widget.playlist.title}" was deleted.', kind: Tone.success);
    if (!mounted) return;
    Navigator.pop(context);
    // Its page has nothing left to show.
    router.canPop() ? router.pop() : router.go('/library/playlists');
  });

  @override
  Widget build(BuildContext context) => Column(
    children: [
      const SheetHead(LucideIcons.triangleAlert, 'Delete Playlist', 'This action cannot be undone', color: danger400),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 16,
          children: [
            if (error case final error?) Notice(error),
            Text(
              'Are you sure you want to permanently delete “${widget.playlist.title}”? All tracks saved within this '
              'playlist will be removed.',
              style: text(14, color: neutral300),
            ),
            Pill('Delete Playlist', onTap: _delete, busy: busy, fill: danger500, height: 48),
            GhostPill('Cancel', size: 14, height: 48, onTap: busy ? null : () => Navigator.pop(context)),
          ],
        ),
      ),
    ],
  );
}
