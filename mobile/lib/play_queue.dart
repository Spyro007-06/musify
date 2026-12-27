import 'dart:math';

import 'models.dart';

enum RepeatMode { off, all, one }

/// A spot in the queue panel: in the songs you queued yourself, or in what comes after the current song.
typedef QueueRef = ({bool queued, int index});

/// What plays, and in which order. The same rules as the website (frontend/stores/player-store.ts), without sound.
///
/// Lists are replaced, never changed in place: screens hand their own lists to [start].
class PlayQueue {
  PlayQueue([Random? random]) : _random = random ?? Random();
  final Random _random;

  Track? current;

  /// Where [current] came from: an album, a playlist, a search.
  List<Track> tracks = [];

  /// The same songs in their own order, for when shuffle goes off.
  List<Track> original = [];

  /// The place in [tracks]. It stays put while a queued song plays.
  int index = 0;

  /// Songs you added with "Add to queue". They play first, and shuffle leaves them alone.
  List<Track> queued = [];

  /// The name shown as "Playing from".
  String? source;

  /// Songs at the end of [tracks] that were added because the queue ran low.
  Set<String> recommended = {};

  bool shuffle = false;
  RepeatMode repeat = RepeatMode.off;

  List<Track> get upcoming => index + 1 < tracks.length ? tracks.sublist(index + 1) : const [];

  /// The song after this one, if it's already known.
  Track? get next =>
      queued.firstOrNull ?? upcoming.firstOrNull ?? (repeat == RepeatMode.all ? tracks.firstOrNull : null);

  /// The place that [back] goes to. While a queued song plays, that's the song it interrupted.
  int get _before => tracks.elementAtOrNull(index)?.id != current?.id ? index : index - 1;

  /// The song before this one, if there is one.
  Track? get previous => _before < 0 ? null : tracks.elementAtOrNull(_before);

  /// Plays [track]. With [context] (the list it was picked from) that list becomes the queue.
  void start(Track track, {List<Track>? context, String? source}) {
    current = track;
    if (context != null && context.isNotEmpty) {
      original = context;
      if (shuffle) {
        tracks = [track, ..._shuffled(context.where((t) => t.id != track.id))];
        index = 0;
      } else {
        tracks = context;
        index = max(0, context.indexWhere((t) => t.id == track.id));
      }
      this.source = source;
      recommended = {};
      return;
    }
    final found = tracks.indexWhere((t) => t.id == track.id);
    if (found < 0) {
      tracks = [track, ...tracks];
      original = [track, ...original];
    }
    index = max(0, found);
  }

  /// Plays a song picked in the queue panel. False when it's no longer there.
  bool pick(QueueRef ref) {
    if (ref.queued) {
      if (ref.index >= queued.length) return false;
      current = queued[ref.index];
      queued = [...queued]..removeAt(ref.index);
      return true;
    }
    final at = index + 1 + ref.index;
    if (at >= tracks.length) return false;
    index = at;
    current = tracks[at];
    return true;
  }

  /// Moves to the next song. False at the end of the queue.
  bool advance() => pick((queued: queued.isNotEmpty, index: 0));

  void startOver() {
    index = 0;
    current = tracks.firstOrNull;
  }

  /// Moves to the song before. False when there is none.
  bool back() {
    final at = _before, track = previous;
    if (track == null) return false;
    index = at;
    current = track;
    return true;
  }

  /// Shuffle only reorders [tracks], around the song it's at.
  void toggleShuffle() {
    final anchor = tracks.elementAtOrNull(index) ?? current;
    shuffle = !shuffle;
    if (shuffle) {
      tracks = [?anchor, ..._shuffled(original.where((t) => t.id != anchor?.id))];
      index = 0;
    } else {
      tracks = original;
      index = max(0, original.indexWhere((t) => t.id == anchor?.id));
    }
  }

  void reshuffle() {
    if (shuffle) tracks = [...tracks.take(index + 1), ..._shuffled(upcoming)];
  }

  void cycleRepeat() => repeat = RepeatMode.values[(repeat.index + 1) % RepeatMode.values.length];

  void add(Track track) => queued = [...queued, track];

  void clearQueued() => queued = [];

  void remove(Iterable<QueueRef> refs) {
    final gone = {
      for (final r in refs)
        if (r.queued) r.index,
    };
    queued = [
      for (final (i, t) in queued.indexed)
        if (!gone.contains(i)) t,
    ];
    _removeUpcoming({
      for (final r in refs)
        if (!r.queued) index + 1 + r.index,
    });
  }

  /// [to] is where the song ends up, counted without it.
  void move({required bool queued, required int from, required int to}) {
    if (queued) {
      this.queued = _moved(this.queued, from, to);
      return;
    }
    tracks = _moved(tracks, index + 1 + from, index + 1 + to);
    if (!shuffle) original = tracks;
  }

  void moveToTop(Iterable<QueueRef> refs) {
    final mine = {
      for (final r in refs)
        if (r.queued) r.index,
    };
    final others = [
      for (final r in refs)
        if (!r.queued) index + 1 + r.index,
    ]..sort();
    queued = [
      for (final (i, t) in queued.indexed)
        if (mine.contains(i)) t,
      for (final i in others) tracks[i],
      for (final (i, t) in queued.indexed)
        if (!mine.contains(i)) t,
    ];
    _removeUpcoming(others.toSet());
  }

  /// Adds similar songs at the end, without the ones already there.
  void appendRecommended(List<Track> more) {
    final have = {for (final t in tracks) t.id};
    final fresh = [
      for (final t in more)
        if (have.add(t.id)) t,
    ];
    tracks = [...tracks, ...fresh];
    original = [...original, ...fresh];
    recommended = {...recommended, for (final t in fresh) t.id};
  }

  void _removeUpcoming(Set<int> positions) {
    if (positions.isEmpty) return;
    final left = [
      for (final (i, t) in tracks.indexed)
        if (!positions.contains(i)) t,
    ];
    if (shuffle) {
      // The same song can be in the list twice: only as many copies go as were removed.
      original = [...original];
      for (final i in positions) {
        final at = original.indexWhere((t) => t.id == tracks[i].id);
        if (at >= 0) original.removeAt(at);
      }
    } else {
      original = left;
    }
    tracks = left;
  }

  static List<Track> _moved(List<Track> list, int from, int to) {
    final result = [...list];
    result.insert(to, result.removeAt(from));
    return result;
  }

  List<Track> _shuffled(Iterable<Track> songs) => songs.toList()..shuffle(_random);

  Json toJson() => {
    'current': current?.json,
    'tracks': tracks,
    // With shuffle off both lists are the same one.
    if (shuffle) 'original': original,
    'index': index,
    'queued': queued,
    'source': source,
    'recommended': recommended.toList(),
    'shuffle': shuffle,
    'repeat': repeat.name,
  };

  void restore(Json json) {
    tracks = Track.list(json['tracks']);
    shuffle = json['shuffle'] == true;
    original = shuffle ? Track.list(json['original']) : tracks;
    index = max(0, min(json['index'] as int? ?? 0, tracks.length - 1));
    queued = Track.list(json['queued']);
    source = json['source'] as String?;
    recommended = {...?(json['recommended'] as List?)?.cast<String>()};
    repeat = RepeatMode.values.asNameMap()[json['repeat']] ?? RepeatMode.off;
    current = json['current'] is Json ? Track(json['current'] as Json) : null;
  }
}
