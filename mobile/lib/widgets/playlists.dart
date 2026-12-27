import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../app.dart';
import '../models.dart';
import '../phone.dart';
import '../screenshots.dart';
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
  final _link = TextEditingController(), _name = TextEditingController();

  /// Where the songs go. After a link that kept some back, the rest go where the first ones went.
  late Playlist? _into = widget.into;

  bool _fromPictures = false;
  final _pictures = <String>[];
  (String what, int done, int total)? _progress;

  /// What came of it, when not every song was found.
  Json? _result;

  @override
  void dispose() {
    _link.dispose();
    _name.dispose();
    super.dispose();
  }

  void _tell(String what, int done, int total) {
    if (mounted) setState(() => _progress = (what, done, total));
  }

  Future<void> _pick() async {
    List<String>? picked;
    try {
      picked = await pickPictures();
    } on Exception {
      // Told below.
    }
    if (!mounted) return;
    setState(() {
      error = picked == null ? 'Couldn’t open your pictures.' : null;
      _pictures.addAll({...?picked}.difference(_pictures.toSet()));
    });
  }

  Future<void> _start() async {
    final url = _link.text.trim();
    if (_fromPictures) {
      if (_pictures.isEmpty) return setState(() => error = 'Choose at least one screenshot.');
      return send(() async => _finish(await _read()));
    }
    // Which apps work is the backend's call. It explains when one doesn't.
    if (!RegExp(r'^(https?://\S+|spotify:playlist:\S+)$', caseSensitive: false).hasMatch(url)) {
      return setState(() => error = 'Paste a link to a playlist, like https://music.youtube.com/playlist?list=…');
    }
    await send(
      () async => _finish(await api.post('/playlists/import/link', {'url': url, 'playlistId': ?_into?.id}) as Json),
    );
  }

  Future<Json> _read() async {
    final name = _name.text.trim(), screenshots = <List<Uint8List>>[];
    for (final (i, picture) in _pictures.indexed) {
      _tell('Preparing screenshots', i, _pictures.length);
      try {
        screenshots.add(await slices(picture));
      } on Exception {
        // Counted below.
      }
    }
    if (screenshots.isEmpty) throw const ApiError(0, 'Those pictures couldn’t be opened. Try other ones.');
    final result = await importScreenshots(
      api,
      screenshots,
      into: _into,
      title: name.isEmpty ? 'Imported playlist' : name,
      tell: _tell,
    );
    return {...result, 'unopened': _pictures.length - screenshots.length};
  }

  void _finish(Json result) {
    final made = Playlist(result['playlist'] as Json), added = result['added'] as int? ?? 0;
    playlistsChanged(made.id);
    final whole = jsonList(result['unmatched']).isEmpty && _shortfalls(result).isEmpty;
    if (!whole && mounted) {
      return setState(() {
        _result = result;
        _progress = null;
        _pictures.clear();
      });
    }
    toast(
      !whole
          ? _outcome(result)
          : _into == null
          ? 'Imported "${made.title}" with all ${result['total']} songs.'
          : added > 0
          ? 'Added ${pluralize(added, 'song')} to "${made.title}".'
          : 'All of those songs are already in "${made.title}".',
      kind: Tone.success,
    );
    if (mounted) _leave(made);
  }

  void _leave(Playlist made) {
    Navigator.pop(context);
    if (widget.into == null) open(playlistPath(made.id));
  }

  static int _count(Json result, String key) => (result[key] as num? ?? 0).toInt();

  static String _outcome(Json result) {
    final total = _count(result, 'total');
    final lost = jsonList(result['unmatched']).length + _count(result, 'notSent');
    return 'Imported ${total - lost} of $total songs into “${Playlist(result['playlist'] as Json).title}”.';
  }

  /// Why there may be more songs than these.
  static List<String> _shortfalls(Json result) {
    final missing = _count(result, 'missing'), unopened = _count(result, 'unopened');
    final notSent = _count(result, 'notSent'), unread = result['unread'];
    return [
      if (missing > 0)
        'That link didn’t show ${pluralize(missing, 'more song')} from the playlist (links give up to 100, and some '
            'songs aren’t available there).',
      if (result['mayHaveMore'] == true) 'A Spotify link only gives the first 100 songs.',
      if (unopened > 0) '${pluralize(unopened, 'picture')} couldn’t be opened.',
      if (unread is Json) '${pluralize(_count(unread, 'count'), 'screenshot')} couldn’t be read: ${unread['reason']}',
      if (notSent > 0) '${pluralize(notSent, 'song')} couldn’t be added because the connection dropped.',
    ];
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      SheetHead(
        LucideIcons.import,
        _into == null ? 'Import a playlist' : 'Add songs',
        _into == null ? 'Bring one from another music app into Musify' : 'Import songs into “${_into!.title}”',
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

  List<Widget> _ask() => [
    Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (word, pictures) in const [('Playlist link', false), ('Screenshots', true)])
          Choice(
            word,
            chosen: _fromPictures == pictures,
            onTap: busy
                ? null
                : () => setState(() {
                    _fromPictures = pictures;
                    error = null;
                  }),
          ),
      ],
    ),
    if (error case final error?) Notice(error),
    if (_fromPictures)
      ..._askForPictures()
    else
      Field(
        'Playlist link',
        _link,
        placeholder: 'https://music.youtube.com/playlist?list=…',
        note:
            'Works with Spotify, YouTube, YouTube Music, Apple Music, JioSaavn, Deezer and Gaana; the playlist must be '
            'public. Songs are matched to our catalog, which can take a minute. Amazon Music, Wynk or another app? Use '
            'Screenshots.',
        keyboard: TextInputType.url,
        enabled: !busy,
        onDone: _start,
      ),
    if (_progress case (final what, final done, final total) when busy) ...[
      Text('$what ($done of $total)', style: text(14, weight: FontWeight.w600)),
      LinearProgressIndicator(
        value: done / total,
        minHeight: 4,
        color: brand400,
        backgroundColor: neutral700,
        borderRadius: BorderRadius.circular(2),
        semanticsLabel: what,
      ),
      Text(
        'You can close this and keep listening. A message tells you when it’s done.',
        style: text(12, color: neutral400),
      ),
    ],
    Pill(busy && !_fromPictures ? 'Matching songs…' : 'Import', onTap: _start, busy: busy, height: 48),
  ];

  List<Widget> _askForPictures() => [
    Text(
      'Open the playlist in any music app and screenshot it, scrolling a bit less than a full screen each time, or take '
      'one scrolling screenshot. Song names are read automatically and matched to our catalog.',
      style: text(13, color: neutral300),
    ),
    GhostPill(
      _pictures.isEmpty ? 'Choose screenshots' : 'Add more screenshots',
      icon: LucideIcons.images,
      size: 14,
      height: 48,
      onTap: busy ? null : _pick,
    ),
    if (_pictures.isNotEmpty)
      Row(
        children: [
          Expanded(child: Text('${pluralize(_pictures.length, 'screenshot')} chosen', style: text(14))),
          IconTap(LucideIcons.x, label: 'Clear screenshots', onTap: busy ? null : () => setState(_pictures.clear)),
        ],
      ),
    if (_into == null)
      Field('Playlist name (optional)', _name, placeholder: 'Imported playlist', max: 100, enabled: !busy),
  ];

  List<Widget> _report(Json result) {
    final made = Playlist(result['playlist'] as Json), lost = jsonList(result['unmatched']);
    final shortfalls = _shortfalls(result);
    return [
      Notice(_outcome(result), color: brand400),
      for (final why in shortfalls) Notice(why, color: warning400),
      if (lost.isNotEmpty) ...[
        Text('Not found (${lost.length})', style: text(14, weight: FontWeight.w600)),
        for (final song in lost)
          Text(
            [song['title'], song['artist']].where((s) => s is String && s.isNotEmpty).join(' · '),
            style: text(13, color: neutral400),
          ),
      ],
      if (shortfalls.isNotEmpty)
        GhostPill(
          'Add the rest from screenshots',
          icon: LucideIcons.images,
          size: 14,
          height: 48,
          onTap: () => setState(() {
            _into = made;
            _fromPictures = true;
            _result = null;
          }),
        ),
      Pill(widget.into == null ? 'Open playlist' : 'Done', height: 48, onTap: () => _leave(made)),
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
