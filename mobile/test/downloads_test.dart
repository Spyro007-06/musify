import 'dart:async';
import 'dart:io';

import 'package:background_downloader/background_downloader.dart';
// ignore: implementation_imports
import 'package:background_downloader/src/permissions.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:musify/downloads.dart';
import 'package:musify/models.dart';

import 'player_test.dart' show FakeApi, FakeStore, song, songs;

/// Android's downloader. It holds tasks until the test says how each one ends.
class FakeLoader implements FileDownloader {
  FakeLoader(this.home);
  final Directory home;
  final tasks = <String, DownloadTask>{};
  final asked = <DownloadTask>[];
  final moved = <String>[];
  var _updates = StreamController<TaskUpdate>();
  final _missed = <TaskUpdate>[];

  /// The app starts anew. What is on its way stays that way.
  void restart() => _updates = StreamController();

  /// Only what goes into the app has a folder.
  File? _file(DownloadTask task) =>
      task.directory.isEmpty ? null : File('${home.path}/${task.directory}/${task.filename}');

  /// Ends a download the way Android does. While the app is [closed], it hears about it at the next start.
  Future<void> end(String id, {String? error, bool closed = false}) async {
    final task = tasks.remove(id)!;
    if (error == null) _file(task)?.writeAsStringSync('sound');
    final update = TaskStatusUpdate(
      task,
      error == null ? TaskStatus.complete : TaskStatus.failed,
      error == null ? null : TaskConnectionException(error),
    );
    closed ? _missed.add(update) : _updates.add(update);
    await pumpEventQueue();
  }

  @override
  Stream<TaskUpdate> get updates => _updates.stream;
  @override
  Future<List<bool>> enqueueAll(Iterable<Task> all) async => [for (final t in all) await enqueue(t)];
  @override
  Future<bool> enqueue(Task task) async {
    asked.add(task as DownloadTask);
    tasks[task.taskId] = task;
    return true;
  }

  @override
  Future<bool> cancelTasksWithIds(Iterable<String> ids) async {
    tasks.removeWhere((id, _) => ids.contains(id));
    return true;
  }

  @override
  Future<List<String>> allTaskIds({
    String group = '',
    bool includeTasksWaitingToRetry = true,
    dynamic allGroups,
  }) async => [...tasks.keys];
  @override
  Future<String?> moveToSharedStorage(
    DownloadTask task,
    SharedStorage to, {
    String directory = '',
    String? mimeType,
  }) async {
    moved.add(task.filename);
    return '/Download/${task.filename}';
  }

  @override
  Permissions get permissions => _Allowed();
  @override
  Future<List<(String, String)>> configure({globalConfig, androidConfig, iOSConfig, desktopConfig}) async => [];
  @override
  Future<void> start({
    bool doTrackTasks = true,
    bool markDownloadedComplete = true,
    bool doRescheduleKilledTasks = true,
    bool autoCleanDatabase = false,
  }) async {
    _missed.forEach(_updates.add);
    _missed.clear();
    await pumpEventQueue(); // The app hears of them before Android answers its next question.
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Allowed implements Permissions {
  @override
  Future<PermissionStatus> status(PermissionType permission) async => PermissionStatus.granted;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

String ids(List<Track> tracks) => tracks.map((t) => t.id).join();

void main() {
  late Directory home;
  late FakeLoader loader;
  late FakeStore store;
  late Downloads downloads;
  late List<String> said;
  void Function()? takeBack;

  /// Starts the app, or starts it again.
  Future<void> open() async {
    loader.restart();
    downloads = Downloads(FakeApi(), store, home, loader);
    downloads.say = (message, {failed = false, undo}) {
      said.add('${failed ? '! ' : ''}$message');
      takeBack = undo;
    };
    await downloads.resume();
  }

  setUp(() async {
    home = Directory.systemTemp.createTempSync('musify-downloads');
    loader = FakeLoader(home);
    store = FakeStore();
    said = [];
    await open();
  });
  tearDown(() => home.deleteSync(recursive: true));

  test('a song is saved once its file is there', () async {
    final track = Track({...song('a').json, 'artwork': 'http://img.test/a.jpg'});
    await downloads.save(track);
    expect((downloads.isComing('a'), downloads.has('a'), downloads.audio('a')), (true, false, null));
    expect(
      [for (final t in loader.asked) '${t.url} ${t.filename}'],
      ['https://cdn.test/a_160.mp4 a.m4a', 'https://img.test/a.jpg a.jpg'],
    );

    await loader.end('a');
    await loader.end('a.jpg');
    expect((downloads.isComing('a'), downloads.has('a')), (false, true));
    expect(File.fromUri(downloads.audio('a')!).readAsStringSync(), 'sound');
    expect(File.fromUri(downloads.cover('http://img.test/a.jpg')!).existsSync(), isTrue);
    expect(said, ['"Song a" is saved in Musify (Library → Downloads).']);
  });

  test('a song that fails leaves nothing behind', () async {
    await downloads.save(song('a'));
    await loader.end('a', error: 'Connection reset');
    expect((downloads.isComing('a'), downloads.has('a')), (false, false));
    expect(said, ['! Couldn\'t save "Song a".']);
    await open();
    expect(downloads.songs, isEmpty);
  });

  test('a list says how it went once, at the end', () async {
    await downloads.save(song('b'));
    await loader.end('b');
    said.clear();
    await downloads.saveAll('p', 'Mix', songs('abc'));
    expect((downloads.batchDone, downloads.batch!.ids.length), (0, 2)); // b was there already.
    await loader.end('a');
    expect((said.length, downloads.busy, downloads.batchDone), (0, true, 1));
    await loader.end('c', error: 'Connection reset');
    expect(said, ["! 1 song couldn't be saved. Tap Download all to retry."]);
    expect(ids(downloads.songs), 'ab');
  });

  test('songs finish while the app is closed', () async {
    final fifty = [for (var i = 0; i < 50; i++) song('$i')];
    await downloads.saveAll('p', 'Mix', fifty);
    for (var i = 0; i < 48; i++) {
      await loader.end('$i', closed: true);
    }
    await loader.end('48', error: 'Connection reset', closed: true);
    await open();
    expect((downloads.songs.length, downloads.batchDone, downloads.batchFailed, downloads.busy), (48, 49, 1, true));
    await loader.end('49');
    expect((downloads.songs.length, downloads.busy), (49, false));
    expect(said, ["! 1 song couldn't be saved. Tap Download all to retry."]);
  });

  test('what Android never got, or dropped, is asked for again at the next start', () async {
    Track art(String id) => Track({...song(id).json, 'artwork': 'https://img.test/$id.jpg'});
    await downloads.saveAll('p', 'Mix', [art('a'), art('b'), art('c')]);
    await loader.end('a', closed: true);
    loader.tasks.removeWhere((id, _) => id != 'b');
    loader.asked.clear();
    await open();
    expect([for (final t in loader.asked) t.taskId], ['c', 'a.jpg', 'b.jpg', 'c.jpg']);
    expect((downloads.batchDone, downloads.busy, said.length), (1, true, 0));
    for (final id in [...loader.tasks.keys]) {
      await loader.end(id);
    }
    expect(ids(downloads.songs), 'abc');
    expect(said, ['"Mix" is saved in Musify (Library → Downloads).']);

    loader.asked.clear();
    await open();
    expect(loader.asked, isEmpty);
  });

  test('a full phone stops the list with one message, and keeps what is saved', () async {
    await downloads.saveAll('p', 'Mix', songs('abcd'));
    await loader.end('a');
    await loader.end('b', error: 'Insufficient space to store the file to be downloaded');
    expect(loader.tasks, isEmpty);
    expect(ids(downloads.songs), 'a');
    expect(said, ['! Not enough space on this device. Free some up and tap Download all again.']);
  });

  test('a song removed on its way stays removed', () async {
    await downloads.save(song('a'));
    await downloads.remove(song('a'));
    await loader.end('a');
    expect(downloads.has('a'), isFalse);
    // On a busy computer the file takes a moment to go.
    final folder = Directory('${home.path}/songs');
    await expectLater(
      Stream.periodic(const Duration(milliseconds: 10), (_) => folder.listSync().isEmpty),
      emitsThrough(true),
    );
  });

  test('removing can be undone', () async {
    await downloads.save(song('a'));
    await loader.end('a');
    await downloads.remove(song('a'));
    expect((downloads.has('a'), said.last), (false, 'Removed "Song a" from Musify.'));
    takeBack!();
    await pumpEventQueue();
    expect(downloads.isComing('a'), isTrue);
  });

  test("a file for the phone's own Downloads folder", () async {
    final track = Track({
      ...song('a').json,
      'title': 'AC/DC: "Live"?',
      'artists': [
        {'id': '1', 'name': 'X'},
      ],
    });
    await downloads.saveToDevice(track);
    await loader.end(loader.tasks.keys.single);
    expect(loader.asked.single.url, 'https://cdn.test/a_320.mp4');
    expect(loader.moved, ['AC_DC_ _Live__ - X.m4a']);
    expect(said.last, "\"AC/DC: \"Live\"?\" is in your phone's Downloads folder.");
    expect(downloads.songs, isEmpty);
  });
}
