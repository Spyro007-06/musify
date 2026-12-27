import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show KeepAliveLink;
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'downloads.dart';
import 'models.dart';
import 'phone.dart';
import 'player.dart';
import 'store.dart';
import 'theme.dart';
import 'widgets/basics.dart';

// What every screen uses. main() makes them before the first frame, tests make their own.
late Store store;
late Api api;
late Player player;
late Downloads downloads;
late GoRouter router;
Likes likes = Likes();
ProviderContainer container = ProviderContainer(retry: (_, _) => null);

/// Until Home shows for the first time.
bool starting = true;

/// What you searched for, so it's still there after a look at another tab.
String lastSearch = '';

// ------ What the backend knows ------

/// The answer to `GET path`, for all screens that show it.
final remote = FutureProvider.autoDispose.family<Object?, String>((ref, path) async {
  final keep = _keep(ref), who = api.user?.id;
  try {
    final url = Uri.parse(path);
    final answer = await api.get(url.path, url.hasQuery ? url.queryParameters : null);
    if (_kept.contains(path) && who != null && who == api.user?.id) {
      unawaited(store.write(_file(path), {'who': who, 'answer': answer}));
    }
    return answer;
  } catch (_) {
    _askAgain(ref, keep);
    rethrow;
  }
});

/// The songs at the top of Home. Their last answers stay on the phone, so the app opens with them instead of with grey
/// shapes, however long the backend takes.
const trendingSongs = '/music/trending', topHits = '/music/top-hits', newReleases = '/music/new-releases';

/// The first hundred tell enough about your taste.
const someLiked = '/music/liked?page=1&limit=100';
const _kept = [trendingSongs, topHits, newReleases, someLiked, recentSongs, recommended, '/playlists'];
String _file(String path) => 'last${path.replaceAll(RegExp(r'\W+'), '-')}';

final _last = Provider.autoDispose.family<Object?, String>((ref, path) {
  if (!_kept.contains(path)) return null;
  final saved = store.read(_file(path));
  return saved['who'] == api.user?.id ? saved['answer'] : null;
});

/// The answer to `GET path`. Until it comes, or when it doesn't, the one from last time.
Object? answerOrLast(WidgetRef ref, String path) => ref.watch(remote(path)).value ?? ref.watch(_last(path));

/// All liked songs, newest first. The first hundred show while the rest loads.
final likedSongs = StreamProvider.autoDispose<List<Track>>((ref) async* {
  final keep = _keep(ref);
  final all = <Track>[], ids = <String>{};
  try {
    // A page can be short, when songs have gone from the catalogue. Only one without anything new is the end.
    for (var page = 1; ; page++) {
      final more = Track.list(await api.get('/music/liked', {'page': '$page', 'limit': '100'}));
      final fresh = [
        for (final t in more)
          if (ids.add(t.id)) t,
      ];
      if (fresh.isEmpty) break;
      yield [...all..addAll(fresh)];
    }
    if (all.isEmpty) yield all;
  } catch (_) {
    _askAgain(ref, keep);
    if (all.isEmpty) rethrow;
  }
});

const recentSongs = '/music/recently-played?page=1&limit=50';

/// Songs picked for you, and why these.
const recommended = '/music/recommended';

/// Whether the website offers another version than this one: Android doesn't update apps from a website by itself.
/// shortcut: any other version counts as newer, compare the numbers if the website ever goes back to an older one
final updateReady = FutureProvider.autoDispose((ref) async {
  _keep(ref);
  try {
    return await api.newestVersion() != version;
  } catch (_) {
    return false;
  }
});

/// Keeps an answer for five minutes after the last screen that shows it, and asks again when one opens later than that.
KeepAliveLink _keep(Ref ref) {
  const fresh = Duration(minutes: 5);
  final link = ref.keepAlive(), since = DateTime.now();
  Timer? end;
  ref
    ..onCancel(() => end = Timer(fresh, link.close))
    ..onResume(() {
      end?.cancel();
      if (DateTime.now().difference(since) > fresh) _ask(ref);
    })
    ..onDispose(() => end?.cancel());
  return link;
}

/// Not in the middle of what Riverpod is doing: it doesn't allow that.
void _ask(Ref ref) => scheduleMicrotask(() {
  if (ref.mounted) ref.invalidateSelf();
});

/// Counts up when it's worth asking again for everything that failed.
final _retries = ValueNotifier(0);

/// An answer that failed is asked for again when a screen opens or comes back that shows it, and with the connection.
void _askAgain(Ref ref, KeepAliveLink keep) {
  keep.close();
  if (!ref.mounted) return;
  // Not right away: a screen that shows the failure must not ask in circles.
  final pause = Timer(const Duration(seconds: 2), () {});
  void retry() => _ask(ref);
  void seen() {
    if (!pause.isActive) retry();
  }

  _retries.addListener(retry);
  ref
    ..onAddListener(seen)
    ..onResume(seen)
    ..onDispose(() {
      pause.cancel();
      _retries.removeListener(retry);
    });
}

/// Hearts tapped in this app. They count everywhere at once, and the backend follows.
class Likes extends ChangeNotifier {
  final _taps = <String, ({Track track, bool liked})>{};
  final _busy = <String>{};

  bool has(Track track) => _taps[track.id]?.liked ?? track.isLiked;

  /// The backend's list of liked songs, with what you just tapped.
  List<Track> applyTo(List<Track> liked) {
    final ids = {for (final t in liked) t.id};
    return [
      for (final tap in _taps.values.toList().reversed)
        if (tap.liked && !ids.contains(tap.track.id)) tap.track,
      for (final t in liked)
        if (_taps[t.id]?.liked ?? true) t,
    ];
  }

  Future<void> toggle(Track track) async {
    if (!api.loggedIn) return askToLogIn();
    if (!_busy.add(track.id)) return;
    final like = !has(track), path = '/music/tracks/${track.id}/like';
    _set(track, like);
    try {
      await (like ? api.post(path) : api.delete(path));
      container.invalidate(likedSongs);
    } on ApiError {
      _set(track, !like);
    } finally {
      _busy.remove(track.id);
    }
  }

  /// Fresh lists from the backend know better, for example after a change on the website.
  void clear() {
    _taps.clear();
    notifyListeners();
  }

  void _set(Track track, bool liked) {
    _taps.remove(track.id); // So the newest is last.
    _taps[track.id] = (track: track, liked: liked);
    player.setLiked(track.id, liked: liked);
    notifyListeners();
  }
}

/// Connects the parts that don't know each other.
void wire() {
  player.say = toast;
  downloads.say = (message, {failed = false, undo}) =>
      toast(message, kind: failed ? Tone.error : Tone.success, action: undo == null ? null : 'Undo', onAction: undo);

  var who = api.user?.id;
  api.addListener(() {
    if (api.user?.id == who) return;
    final leaving = who != null;
    who = api.user?.id;
    if (leaving) {
      player.clear();
      unawaited(forgetSong());
      for (final path in _kept) {
        unawaited(store.write(_file(path), {}));
      }
      // Your own pages ask for a login again. Not after a login: the router's answer comes late, and would bring back
      // the form that has just closed.
      router.refresh();
    }
    lastSearch = '';
    forgetAnswers();
  });

  api.reached.addListener(() {
    if (api.reached.value) _retries.value++;
  });

  // Lists from this morning are of no use in the evening.
  var hidden = DateTime.now();
  _lifecycle?.dispose();
  _lifecycle = AppLifecycleListener(
    onHide: () => hidden = DateTime.now(),
    onShow: () {
      if (DateTime.now().difference(hidden) > const Duration(minutes: 30)) forgetAnswers();
    },
    // Back from the settings, where the connection may have been switched on.
    onResume: () {
      if (!api.reached.value) _retries.value++;
    },
  );
}

AppLifecycleListener? _lifecycle;

/// Every start of the app deals the rows on Home anew, but they hold still while you use it.
int _deal = Random().nextInt(1 << 32);
List<T> dealt<T>(List<T> items, String? Function(T item) id) =>
    [...items]..sort((a, b) => Object.hash(_deal, id(a)).compareTo(Object.hash(_deal, id(b))));

/// After a login, a change of language or a long break: everything is asked for again.
void forgetAnswers() {
  _deal = Random().nextInt(1 << 32);
  likes.clear();
  container
    ..invalidate(remote)
    ..invalidate(likedSongs);
}

// ------ Going places and saying things ------

/// Opens a screen on top of this one, but not twice when tapped twice.
void open(String path) {
  if ('${router.state.uri}' != path) router.push(path);
}

/// Login, and then back to where you are, or on to [next].
void askToLogIn([String? next]) => open(next == null ? '/login' : '/login?redirect=${Uri.encodeComponent(next)}');

/// "Add to queue" from any song.
void addToQueue(Track track) {
  if (player.add(track)) {
    toast('Added "${track.title}" to queue', kind: Tone.success, action: 'Open', onAction: () => open('/queue'));
  }
}

enum Tone {
  success(LucideIcons.circleCheck, brand400, 3500),
  error(LucideIcons.circleAlert, danger400, 6000),
  warning(LucideIcons.triangleAlert, warning400, 5000),
  info(LucideIcons.info, info400, 3500);

  const Tone(this.icon, this.color, this.ms);
  final IconData icon;
  final Color color;
  final int ms;
}

final messenger = GlobalKey<ScaffoldMessengerState>();

/// A short message above the player.
void toast(String message, {Tone kind = Tone.info, String? action, VoidCallback? onAction}) {
  final host = messenger.currentState;
  if (host == null) return;
  host
    ..clearSnackBars()
    ..showSnackBar(
      SnackBar(
        duration: Duration(milliseconds: kind.ms),
        // An action must stay reachable for someone who needs longer.
        persist: false,
        behavior: SnackBarBehavior.floating,
        backgroundColor: Colors.transparent,
        elevation: 0,
        padding: EdgeInsets.zero,
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
        content: Container(
          padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
          decoration: BoxDecoration(
            color: neutral900.withValues(alpha: .97),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: kind.color.withValues(alpha: .3)),
          ),
          child: Row(
            children: [
              Icon(kind.icon, size: 18, color: kind.color),
              const SizedBox(width: 10),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(message, style: text(13, color: neutral200)),
                ),
              ),
              if (action != null)
                Tap(
                  onTap: () {
                    host.hideCurrentSnackBar();
                    onAction!();
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                    child: Text(
                      action,
                      style: text(13, weight: FontWeight.w700, color: brand400),
                    ),
                  ),
                ),
              IconTap(LucideIcons.x, label: 'Dismiss notification', size: 16, onTap: host.hideCurrentSnackBar),
            ],
          ),
        ),
      ),
    );
}

/// The menu and other things that come up from below.
Future<T?> showSheet<T>(BuildContext context, List<Widget> children) => showModalBottomSheet<T>(
  context: context,
  useRootNavigator: true,
  isScrollControlled: true,
  backgroundColor: neutral900,
  barrierColor: Colors.black54,
  shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
  builder: (sheet) => SafeArea(
    child: SingleChildScrollView(
      // Above the keyboard, when there is something to type.
      padding: EdgeInsets.fromLTRB(0, 12, 0, 12 + MediaQuery.viewInsetsOf(sheet).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, children: children),
    ),
  ),
);

/// Light vibration for songs you start by tapping them.
void buzz() => HapticFeedback.lightImpact();
