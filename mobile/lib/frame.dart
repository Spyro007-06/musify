import 'package:cached_network_image/cached_network_image.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'downloads.dart';
import 'models.dart';
import 'screens/settings.dart';
import 'theme.dart';
import 'tint.dart';
import 'widgets/basics.dart';
import 'widgets/media.dart';
import 'widgets/swipe.dart';

/// What stays while the page in the middle changes: the brand and your account on top, the player and the tabs below.
class Frame extends StatelessWidget {
  const Frame({super.key, required this.path, required this.child});
  final String path;
  final Widget child;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: api,
    builder: (context, _) {
      final first = api.loggedIn ? '/home' : '/search';
      return PopScope(
        // Back goes to the first tab before it leaves the app. Pages on top of a tab close by themselves.
        canPop: path == first,
        onPopInvokedWithResult: (left, _) {
          if (!left) router.go(first);
        },
        child: Scaffold(
          body: Column(
            children: [
              _TopBar(api.user),
              const SlowNotice(),
              Expanded(
                // The bar above already keeps clear of the status bar.
                child: MediaQuery.removePadding(context: context, removeTop: true, child: child),
              ),
            ],
          ),
          bottomNavigationBar: Column(
            mainAxisSize: MainAxisSize.min,
            children: [const _DownloadBar(), const MiniPlayer(), _Tabs(path)],
          ),
        ),
      );
    },
  );
}

/// musify.
class Brand extends StatelessWidget {
  const Brand({super.key, this.mark = 28, this.size = 18});
  final double mark, size;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Musify',
    excludeSemantics: true,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: mark / 3.5,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(mark * .27),
          child: Image.asset('assets/mark.png', width: mark, height: mark),
        ),
        Text.rich(
          TextSpan(
            text: 'musify',
            children: [
              TextSpan(
                text: '.',
                style: display(size, color: brand400),
              ),
            ],
          ),
          style: display(size).copyWith(letterSpacing: size * -.06),
        ),
      ],
    ),
  );
}

/// Nothing comes back for a while when the backend was asleep.
class SlowNotice extends StatelessWidget {
  const SlowNotice({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: api.slow,
    builder: (context, slow, _) => AnimatedSize(
      duration: const Duration(milliseconds: 200),
      alignment: Alignment.topCenter,
      child: !slow
          ? const SizedBox(width: double.infinity)
          : Semantics(
              liveRegion: true,
              child: Container(
                width: double.infinity,
                color: neutral900,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Row(
                  spacing: 10,
                  children: [
                    const Spinner(size: 14, color: brand400),
                    Expanded(
                      child: Text(
                        "Taking longer than usual to connect. Hang tight, it'll pick up where you left off.",
                        style: text(12, color: neutral300),
                      ),
                    ),
                  ],
                ),
              ),
            ),
    ),
  );
}

class _TopBar extends StatelessWidget {
  const _TopBar(this.user);
  final User? user;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      color: surface,
      border: Border(bottom: BorderSide(color: neutral800)),
    ),
    child: SafeArea(
      bottom: false,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.only(left: 16, right: 6),
          child: Row(
            children: [
              const Expanded(
                child: Align(alignment: Alignment.centerLeft, child: Brand()),
              ),
              if (user case final user?) ...[
                IconTap(LucideIcons.languages, label: 'Languages', onTap: () => chooseLanguages(context)),
                _Avatar(user),
              ] else ...[
                Tap(
                  onTap: askToLogIn,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      'Log in',
                      style: text(13, weight: FontWeight.w500, color: neutral300),
                    ),
                  ),
                ),
                Pill('Sign up', onTap: () => open('/signup'), fill: brand400, size: 13, height: 36),
                const SizedBox(width: 10),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

class _Avatar extends StatelessWidget {
  const _Avatar(this.user);
  final User user;

  /// Read once per login.
  static final _photos = Expando<ImageProvider>();

  @override
  Widget build(BuildContext context) {
    final name = user.displayName ?? user.username ?? '';
    return Tap(
      label: 'Account',
      onTap: () => showSheet<void>(context, [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
          child: Row(
            spacing: 14,
            children: [
              _circle(44),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, style: text(16, weight: FontWeight.w600)),
                    if (user.email ?? user.username case final line?)
                      Text(
                        line,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text(13, color: neutral400),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1, color: neutral800),
        SheetRow(
          const Icon(LucideIcons.chartColumn, size: 20, color: neutral400),
          'Your Stats',
          () => open('/library/stats'),
        ),
        SheetRow(const Icon(LucideIcons.settings, size: 20, color: neutral400), 'Settings', () => open('/settings')),
        SheetRow(const Icon(LucideIcons.logOut, size: 20, color: danger400), 'Log out', () async {
          await api.logout();
          router.go('/login');
        }, color: danger400),
      ]),
      child: SizedBox.square(dimension: 48, child: Center(child: _circle(28))),
    );
  }

  /// Your photo, or your initials without one.
  Widget _circle(double size) {
    final initials = Text(
      (user.displayName ?? user.username ?? '').characters.take(2).toString().toUpperCase(),
      textScaler: TextScaler.noScaling, // It has to fit the circle.
      style: text(size * .39, weight: FontWeight.w600),
    );
    final photo = _photos[user.json] ??= _photo();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      clipBehavior: Clip.antiAlias,
      decoration: const BoxDecoration(color: neutral700, shape: BoxShape.circle),
      child: photo == null
          ? initials
          : Image(
              image: photo,
              width: size,
              height: size,
              fit: BoxFit.cover,
              excludeFromSemantics: true,
              errorBuilder: (_, _, _) => initials,
            ),
    );
  }

  ImageProvider? _photo() {
    try {
      final address = Uri.parse(user.avatar ?? '');
      // An uploaded photo is inside the address itself: data:image/jpeg;base64,…
      if (address.data case final upload?) return MemoryImage(upload.contentAsBytes());
      return address.hasAuthority ? CachedNetworkImageProvider('${address.replace(scheme: 'https')}') : null;
    } on FormatException {
      return null;
    }
  }
}

class _Tabs extends StatelessWidget {
  const _Tabs(this.path);
  final String path;

  static const _tabs = [
    ('/home', 'Home', LucideIcons.house),
    ('/search', 'Search', LucideIcons.search),
    ('/ai/playlist', 'AI Playlist', LucideIcons.wandSparkles),
    ('/library', 'Library', LucideIcons.library),
  ];

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      color: surface,
      border: Border(top: BorderSide(color: neutral800)),
    ),
    child: SafeArea(
      top: false,
      child: Row(
        children: [
          for (final (to, label, icon) in _tabs)
            Expanded(
              child: Tap(
                label: label,
                selected: path.startsWith(to),
                onTap: () => api.loggedIn || to == '/search' || to == '/library' && downloads.songs.isNotEmpty
                    ? router.go(to)
                    : askToLogIn(to),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 56),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    spacing: 4,
                    children: [
                      Icon(icon, size: 18, color: path.startsWith(to) ? brand300 : neutral400),
                      Text(
                        label,
                        textAlign: TextAlign.center,
                        style: text(
                          12,
                          weight: path.startsWith(to) ? FontWeight.w600 : FontWeight.w400,
                          color: path.startsWith(to) ? brand300 : neutral400,
                          height: 1.2,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

/// The song that plays, on every page.
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: player,
    builder: (context, _) {
      final track = player.current;
      if (track == null) return const SizedBox.shrink();
      // In the colours of the cover, as the whole player that comes out of it.
      return Tinted(
        track.artwork,
        builder: (context, tint) => Container(
          margin: const EdgeInsets.fromLTRB(8, 0, 8, 8),
          clipBehavior: Clip.antiAlias,
          decoration: ShapeDecoration(
            color: tint.back,
            shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(16)),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    // Up for the whole player, sideways for another song.
                    child: GestureDetector(
                      onVerticalDragEnd: (drag) {
                        if (drag.velocity.pixelsPerSecond.dy < -300) open('/player');
                      },
                      excludeFromSemantics: true,
                      child: ClipRect(
                        child: Swipe(
                          onLeft: player.next,
                          onRight: () => player.previous(restart: false),
                          child: Tap(
                            label: 'Open player. ${track.title}, ${track.artistNames}',
                            onTap: () => open('/player'),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 56),
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
                                child: Row(
                                  spacing: 12,
                                  children: [
                                    Cover(track.artwork, size: 40, icon: LucideIcons.disc3),
                                    Expanded(child: SongTitle(track, size: 13.5, note: player.error)),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Heart(track, color: Colors.white, liked: tint.accent),
                  Padding(
                    padding: const EdgeInsets.only(left: 4, right: 12),
                    child: PlayDisc(
                      playing: player.playing,
                      busy: player.waiting,
                      fill: tint.accent,
                      onTap: player.toggle,
                    ),
                  ),
                ],
              ),
              ExcludeSemantics(
                child: ValueListenableBuilder(
                  valueListenable: player.position,
                  builder: (_, position, _) => LinearProgressIndicator(
                    value: _part(position.inMilliseconds, player.duration.inMilliseconds),
                    minHeight: 3,
                    color: tint.accent,
                    backgroundColor: const Color(0x24ffffff),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

double _part(int done, int all) => all <= 0 ? 0 : (done / all).clamp(0, 1);

/// How far a "Download all" is.
class _DownloadBar extends StatelessWidget {
  const _DownloadBar();

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: downloads,
    builder: (context, _) {
      final Downloads(:batch, :batchDone, :batchFailed, :busy) = downloads;
      if (batch == null) return const SizedBox.shrink();
      final total = batch.ids.length;
      final what = busy
          ? 'Downloading "${batch.title}"'
          : batchFailed > 0
          ? 'Finished "${batch.title}"'
          : 'Saved "${batch.title}"';
      final count = '$batchDone/$total${batchFailed > 0 ? ' · $batchFailed failed' : ''}';
      return Semantics(
        label: 'Download progress',
        value: '$what, $count',
        excludeSemantics: true,
        child: Container(
          margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
          decoration: BoxDecoration(
            color: neutral900,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: neutral800),
          ),
          child: Column(
            spacing: 8,
            children: [
              Row(
                spacing: 8,
                children: [
                  Expanded(
                    child: Text(
                      what,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text(12, weight: FontWeight.w600),
                    ),
                  ),
                  Text(count, style: text(12, color: neutral400)),
                ],
              ),
              ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(
                  value: _part(batchDone, total),
                  minHeight: 6,
                  color: brand500,
                  backgroundColor: neutral800,
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}
