import 'dart:async';
import 'dart:io';

import 'package:background_downloader/background_downloader.dart';
import 'package:flutter/foundation.dart';

import 'api.dart';
import 'engine.dart';
import 'models.dart';
import 'store.dart';

/// A "Download all": which songs it was for, and how far it got.
typedef Batch = ({String id, String title, List<String> ids});

/// Songs kept on this phone. They play without a connection.
///
/// The list names every song you asked for, but one only counts as saved when its file is there. Android's downloader
/// works on after the app is closed, and puts a file in place once it's complete, so that is all there is to check.
/// Whatever is neither there nor on its way is asked for again when the app starts.
class Downloads extends ChangeNotifier {
  /// [home] is the app's own folder.
  Downloads(this._api, this._store, Directory home, this._loader) : _dir = Directory('${home.path}/$_folder') {
    final json = _store.read('downloads');
    _songs = Track.list(json['songs']);
    if (json['batch'] case {'id': final String id, 'title': final String title, 'ids': final List ids}) {
      batch = (id: id, title: title, ids: ids.cast());
    }
    _dir.createSync(recursive: true);
    final files = {for (final f in _dir.listSync()) f.uri.pathSegments.last};
    for (final track in _songs) {
      (files.contains('${track.id}.m4a') ? _saved : _coming).add(track.id);
      if (files.contains('${track.id}.jpg')) _addCover(track);
    }
  }

  final Api _api;
  final Store _store;
  final Directory _dir;
  final FileDownloader _loader;

  /// Shows a message. [undo] offers to take it back.
  void Function(String message, {bool failed, VoidCallback? undo}) say = (_, {failed = false, undo}) {};

  List<Track> _songs = [];
  final _saved = <String>{}, _coming = <String>{};
  final _covers = <String, Uri>{};

  Batch? batch;

  /// The phone ran out of space during [batch].
  bool full = false;

  /// Saved songs, newest first.
  List<Track> get songs => [
    for (final t in _songs)
      if (_saved.contains(t.id)) t,
  ];

  bool has(String id) => _saved.contains(id);
  bool isComing(String id) => _coming.contains(id);

  int get batchDone => batch?.ids.where((id) => !_coming.contains(id)).length ?? 0;
  int get batchFailed => batch?.ids.where((id) => !_coming.contains(id) && !_saved.contains(id)).length ?? 0;
  bool get busy => batch != null && batchDone < batch!.ids.length;

  Uri? audio(String id) => _saved.contains(id) ? _file(id, 'm4a').uri : null;

  /// The saved copy of a cover.
  Uri? cover(String? artwork) => _covers[artwork];

  /// Picks up what happened while the app was closed.
  Future<void> resume() async {
    _loader.updates.listen(_onUpdate);
    await _loader.configure(
      globalConfig: [
        // More at once would split a weak connection and stall them all.
        (Config.holdingQueue, (3, null, null)),
        (Config.checkAvailableSpace, 100),
      ],
    );
    await _loader.start(doTrackTasks: false);
    if (!busy) batch = null;
    notifyListeners();
    // Closing the app too soon leaves Android with half the list, and a force stop with none of it.
    final onWay = {...await _loader.allTaskIds(allGroups: true)};
    await _fetch(
      [
        for (final t in _songs)
          if (isComing(t.id) && !onWay.contains(t.id)) t,
      ],
      [
        for (final t in _songs)
          if (!_covers.containsKey(t.artwork) && !onWay.contains('${t.id}.jpg')) t,
      ],
    );
  }

  Future<void> save(Track track) => _save([track]);

  /// Saves every song of a list that isn't saved yet.
  Future<void> saveAll(String id, String title, List<Track> tracks) async {
    final todo = [
      for (final t in tracks)
        if (!has(t.id) && !isComing(t.id)) t,
    ];
    if (busy || todo.isEmpty) return;
    batch = (id: id, title: title, ids: [for (final t in todo) t.id]);
    full = false;
    await _save(todo);
  }

  Future<void> remove(Track track) async {
    await _forget(track.id);
    say('Removed "${track.title}" from Musify.', undo: () => save(track));
  }

  /// The song's file itself, for the phone's own Downloads folder.
  Future<void> saveToDevice(Track track) async {
    const storage = PermissionType.androidSharedStorage; // Only Android 9 and older ask.
    if (await _loader.permissions.status(storage) != PermissionStatus.granted &&
        await _loader.permissions.request(storage) != PermissionStatus.granted) {
      return say("Musify isn't allowed to save files on this phone.", failed: true);
    }
    try {
      // Android allows 255 bytes, and a Telugu or Hindi letter takes three.
      final name = '${track.title} - ${track.artistNames}'.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_');
      await _loader.enqueue(
        DownloadTask(
          url: '${await _address(track)}',
          filename: '${name.length > 80 ? name.substring(0, 80) : name}.m4a',
          baseDirectory: BaseDirectory.temporary,
          group: _device,
          displayName: track.title,
          retries: 3,
        ),
      );
      say('Downloading "${track.title}" to this device…');
    } on ApiError catch (e) {
      say(e.message, failed: true);
    }
  }

  // ------

  static const _folder = 'songs';
  static const _song = 'song', _cover = 'cover', _device = 'device';

  File _file(String id, String type) => File('${_dir.path}/$id.$type');

  void _addCover(Track track) {
    if (track.artwork case final url?) _covers[url] = _file(track.id, 'jpg').uri;
  }

  Future<Uri> _address(Track track) async {
    if (Uri.tryParse(track.audioUrl ?? '') case final url? when url.hasAuthority) return url.replace(scheme: 'https');
    final data = await _api.get('/music/tracks/${track.id}/stream', {'prefetch': 'true'});
    return Uri.parse((data as Json)['url'] as String);
  }

  Future<void> _save(List<Track> tracks) async {
    final ids = {for (final t in tracks) t.id};
    _coming.addAll(ids);
    _songs = [
      ...tracks,
      for (final t in _songs)
        if (!ids.contains(t.id)) t,
    ];
    _write();
    await _fetch(tracks, tracks);
  }

  /// Hands it to Android's downloader, songs first.
  Future<void> _fetch(List<Track> songs, List<Track> covers) async {
    DownloadTask task(String group, Track track, Uri url, String type) => DownloadTask(
      taskId: group == _song ? track.id : '${track.id}.$type',
      url: '$url',
      baseDirectory: BaseDirectory.applicationSupport,
      directory: _folder,
      filename: '${track.id}.$type',
      group: group,
      displayName: track.title,
      priority: group == _song ? 5 : 6,
      retries: 3,
      allowPause: true, // Lets a long one go on where Android stopped it.
    );
    final tasks = <DownloadTask>[];
    for (final track in songs) {
      try {
        // Half the size of the best quality, and still clear on a phone.
        tasks.add(task(_song, track, atBitrate(await _address(track), 160), 'm4a'));
      } catch (_) {
        await _failed(track.id);
      }
    }
    for (final track in covers) {
      final url = Uri.tryParse(track.artwork ?? '');
      if (url == null || !url.hasAuthority || !(has(track.id) || isComing(track.id))) continue;
      tasks.add(task(_cover, track, url.replace(scheme: 'https'), 'jpg'));
    }
    if (tasks.isNotEmpty) await _loader.enqueueAll(tasks);
  }

  Future<void> _onUpdate(TaskUpdate update) async {
    if (update is! TaskStatusUpdate || !update.status.isFinalState) return;
    final task = update.task as DownloadTask, done = update.status == TaskStatus.complete;
    if (task.group == _device) {
      final moved = done ? await _loader.moveToSharedStorage(task, SharedStorage.downloads) : null;
      return moved == null
          ? say('Couldn\'t save "${task.displayName}" to this device.', failed: true)
          : say('"${task.displayName}" is in your phone\'s Downloads folder.');
    }
    final id = task.filename.split('.').first;
    final track = _songs.where((t) => t.id == id).firstOrNull;
    // Removed while it was on its way.
    if (track == null) return done ? _file(id, task.filename.split('.').last).delete().then<void>((_) {}) : null;
    if (task.group == _cover) {
      if (done) _addCover(track);
      return notifyListeners();
    }
    if (!_coming.contains(id)) return;
    if (done) {
      _coming.remove(id);
      _saved.add(id);
      notifyListeners();
      return _afterOne(track, saved: true);
    }
    // It has an error of its own for this, but gives that to some lost connections too.
    if (update.exception?.description.contains(RegExp('Insufficient space|ENOSPC|No space left')) ?? false) {
      // Every other song would fail the same way.
      full = true;
      final rest = [..._coming];
      _coming.clear();
      await _loader.cancelTasksWithIds([
        for (final id in rest) ...[id, '$id.jpg'],
      ]);
      for (final id in rest) {
        await _forget(id);
      }
      return _afterOne(track, saved: false);
    }
    await _failed(id);
  }

  Future<void> _failed(String id) async {
    final track = _songs.where((t) => t.id == id).firstOrNull;
    if (track == null) return;
    await _forget(id);
    _afterOne(track, saved: false);
  }

  /// Says how it went: for a single song at once, for a whole list when it's through.
  void _afterOne(Track track, {required bool saved}) {
    final run = batch;
    if (run == null || !run.ids.contains(track.id)) {
      return saved
          ? say('"${track.title}" is saved in Musify (Library → Downloads).')
          : say(full ? _noSpace : 'Couldn\'t save "${track.title}".', failed: true);
    }
    if (busy) return;
    if (full) {
      say('$_noSpace Free some up and tap Download all again.', failed: true);
    } else if (batchFailed > 0) {
      say("${pluralize(batchFailed, 'song')} couldn't be saved. Tap Download all to retry.", failed: true);
    } else {
      say('"${run.title}" is saved in Musify (Library → Downloads).');
    }
    Timer(const Duration(seconds: 4), () {
      if (batch != run) return;
      batch = null;
      _write();
    });
  }

  static const _noSpace = 'Not enough space on this device.';

  Future<void> _forget(String id) async {
    _coming.remove(id);
    _saved.remove(id);
    _covers.removeWhere((_, file) => file == _file(id, 'jpg').uri);
    _songs = [
      for (final t in _songs)
        if (t.id != id) t,
    ];
    _write();
    for (final file in [_file(id, 'm4a'), _file(id, 'jpg')]) {
      if (file.existsSync()) await file.delete();
    }
  }

  void _write() {
    unawaited(
      _store.write('downloads', {
        'songs': _songs,
        if (batch case final run?) 'batch': {'id': run.id, 'title': run.title, 'ids': run.ids},
      }),
    );
    notifyListeners();
  }
}
