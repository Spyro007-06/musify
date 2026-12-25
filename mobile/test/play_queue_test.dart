import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:musify/models.dart';
import 'package:musify/play_queue.dart';

Track song(String id) => Track({'id': id, 'title': 'Song $id'});
List<Track> songs(String ids) => [for (final id in ids.split('')) song(id)];
String ids(Iterable<Track> tracks) => tracks.map((t) => t.id).join();

/// Playing [playing] from the list [list].
PlayQueue playing(String playing, String list) =>
    PlayQueue(Random(1))..start(song(playing), context: songs(list), source: 'Test');

void main() {
  test('a song from a list plays on through that list', () {
    final q = playing('b', 'abc');
    expect(q.next?.id, 'c');
    expect(q.advance(), true);
    expect(q.current?.id, 'c');
    expect(q.advance(), false, reason: 'end of the queue');
  });

  test('queued songs play first, in the order they were added, then the list goes on', () {
    final q = playing('a', 'abc')
      ..add(song('x'))
      ..add(song('y'));
    final order = [for (var i = 0; i < 4; i++) (q..advance()).current!];
    expect(ids(order), 'xybc');
    expect(q.queued, isEmpty);
  });

  test('shuffle leaves queued songs alone and off restores the order', () {
    final q = playing('c', 'abcdefgh')
      ..add(song('x'))
      ..add(song('y'));
    q.toggleShuffle();
    expect(ids(q.queued), 'xy');
    expect(q.tracks.first.id, 'c', reason: 'the playing song stays the current one');
    expect(ids(q.tracks).split('')..sort(), 'abcdefgh'.split(''));
    expect(ids(q.tracks), isNot('cabdefgh'), reason: 'the rest is shuffled');
    q.toggleShuffle();
    expect(ids(q.tracks), 'abcdefgh');
    expect(q.next?.id, 'x');
    expect(ids(q.upcoming), 'defgh');
  });

  test('shuffle while a queued song plays keeps the place in the list', () {
    final q = playing('b', 'abcd')
      ..add(song('x'))
      ..advance();
    expect(q.current?.id, 'x');
    q.toggleShuffle();
    expect(q.tracks.first.id, 'b');
    q.toggleShuffle();
    expect(ids(q.upcoming), 'cd');
  });

  test('a list started with shuffle on begins with the picked song', () {
    final q = PlayQueue(Random(1))
      ..toggleShuffle()
      ..start(song('d'), context: songs('abcdef'));
    expect(q.tracks.first.id, 'd');
    expect(q.tracks.length, 6);
    q.toggleShuffle();
    expect(ids(q.upcoming), 'ef');
  });

  test('reshuffle only changes what comes next', () {
    final q = playing('a', 'abcdefgh')
      ..toggleShuffle()
      ..advance()
      ..advance();
    final before = ids(q.tracks);
    q.reshuffle();
    expect(ids(q.tracks).substring(0, 3), before.substring(0, 3));
    expect(ids(q.tracks), isNot(before));
  });

  test('repeat: off ends, all starts over, one is the player\'s job', () {
    final q = playing('b', 'ab');
    expect(q.next, null);
    q.cycleRepeat();
    expect(q.repeat, RepeatMode.all);
    expect(q.next?.id, 'a');
    expect(q.advance(), false);
    q.startOver();
    expect(q.current?.id, 'a');
    q.cycleRepeat();
    expect(q.repeat, RepeatMode.one);
    q.cycleRepeat();
    expect(q.repeat, RepeatMode.off);
  });

  test('previous goes back, and after a queued song to the one it interrupted', () {
    final q = playing('b', 'abc')
      ..add(song('x'))
      ..advance();
    expect(q.back(), true);
    expect(q.current?.id, 'b');
    expect(q.back(), true);
    expect(q.current?.id, 'a');
    expect(q.back(), false);
    expect(q.current?.id, 'a');
  });

  test('remove, move and clear never touch the current song', () {
    final q = playing('b', 'abcdef')
      ..add(song('x'))
      ..add(song('y'))
      ..add(song('z'));
    q.remove([(queued: true, index: 1), (queued: false, index: 0), (queued: false, index: 2)]);
    expect((ids(q.queued), ids(q.upcoming)), ('xz', 'df'));
    q.move(queued: false, from: 1, to: 0);
    q.move(queued: true, from: 0, to: 1);
    expect((ids(q.queued), ids(q.upcoming)), ('zx', 'fd'));
    q.clearQueued();
    expect((q.current?.id, ids(q.queued), ids(q.tracks)), ('b', '', 'abfd'));
  });

  test('removing with shuffle on also leaves the original order without it', () {
    final q = playing('a', 'aabc')..toggleShuffle();
    final at = q.upcoming.indexWhere((t) => t.id == 'b');
    q.remove([(queued: false, index: at)]);
    q.toggleShuffle();
    expect(ids(q.tracks), 'aac');
  });

  test('move to top puts the selection first among the queued songs', () {
    final q = playing('a', 'abcd')
      ..add(song('x'))
      ..add(song('y'));
    q.moveToTop([(queued: false, index: 2), (queued: true, index: 1), (queued: false, index: 0)]);
    expect((ids(q.queued), ids(q.upcoming)), ('ybdx', 'c'));
  });

  test('picking a later song in the queue panel jumps there', () {
    final q = playing('a', 'abcd')
      ..add(song('x'))
      ..add(song('y'));
    expect(q.pick((queued: false, index: 1)), true);
    expect((q.current?.id, ids(q.queued), ids(q.upcoming)), ('c', 'xy', 'd'));
    expect(q.pick((queued: true, index: 1)), true);
    expect((q.current?.id, ids(q.queued), ids(q.upcoming)), ('y', 'x', 'd'));
    expect(q.pick((queued: true, index: 5)), false);
  });

  test('similar songs are added once', () {
    final q = playing('a', 'ab')..appendRecommended(songs('bccd'));
    expect(ids(q.tracks), 'abcd');
    expect(q.recommended, {'c', 'd'});
    q.start(song('x'), context: songs('xy'));
    expect(q.recommended, isEmpty, reason: 'a new list has none yet');
  });

  test('a song from outside the queue goes in front', () {
    final q = playing('a', 'ab')..start(song('x'));
    expect((q.current?.id, ids(q.tracks)), ('x', 'xab'));
    q.start(song('b'));
    expect((q.current?.id, ids(q.tracks)), ('b', 'xab'));
  });

  test('saved and restored, it is the same queue', () {
    for (final shuffle in [false, true]) {
      final q = playing('b', 'abcde')
        ..add(song('x'))
        ..cycleRepeat();
      if (shuffle) q.toggleShuffle();
      final back = PlayQueue()..restore(jsonDecode(jsonEncode(q.toJson())) as Json);
      expect(ids(back.tracks), ids(q.tracks));
      expect(ids(back.original), ids(q.original));
      expect((back.current?.title, back.index, ids(back.queued), back.source), ('Song b', q.index, 'x', 'Test'));
      expect((back.shuffle, back.repeat), (shuffle, RepeatMode.all));
    }
    expect((PlayQueue()..restore({})).current, null, reason: 'nothing saved');
  });
}
