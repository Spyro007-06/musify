import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'frame.dart';
import 'screens/ai.dart';
import 'screens/album.dart';
import 'screens/artist.dart';
import 'screens/discover.dart';
import 'screens/downloads.dart';
import 'screens/home.dart';
import 'screens/library.dart';
import 'screens/login.dart';
import 'screens/player.dart';
import 'screens/playlist.dart';
import 'screens/queue.dart';
import 'screens/search.dart';
import 'screens/settings.dart';
import 'screens/stats.dart';
import 'screens/wrapped.dart';

/// The website's addresses. Without a login you can look around and listen; what is yours asks for one.
/// Saved songs always open: the login may have run out since, and there may be no connection to renew it.
GoRouter makeRouter({String? start}) => GoRouter(
  initialLocation: start ?? (api.loggedIn || downloads.songs.isEmpty ? '/home' : '/library'),
  redirect: (_, state) {
    final path = state.matchedLocation;
    final yours = const ['/home', '/library', '/ai', '/settings'].any(path.startsWith);
    if (api.loggedIn || !yours || path == '/library/downloads') return null;
    if (path == '/library' && downloads.songs.isNotEmpty) return '/library/downloads';
    return '/login?redirect=${Uri.encodeComponent(path)}';
  },
  routes: [
    ShellRoute(
      builder: (_, state, child) => Frame(path: state.uri.path, child: child),
      routes: [
        _tab('/home', const HomeScreen()),
        _tab('/search', const SearchScreen()),
        _tab('/ai/playlist', const AiScreen()),
        _tab('/library', const LibraryScreen()),
        GoRoute(path: '/library/liked', builder: (_, _) => const LikedScreen()),
        GoRoute(path: '/library/playlists', builder: (_, _) => const PlaylistsScreen()),
        GoRoute(path: '/library/recently-played', builder: (_, _) => const RecentScreen()),
        GoRoute(path: '/library/downloads', builder: (_, _) => const DownloadsScreen()),
        GoRoute(path: '/library/stats', builder: (_, _) => const StatsScreen()),
        GoRoute(path: '/settings', builder: (_, _) => const SettingsScreen()),
        GoRoute(path: '/discover', builder: (_, _) => const DiscoverScreen()),
        GoRoute(
          path: '/browse',
          builder: (_, state) {
            final genre = state.uri.queryParameters['genre'] ?? '';
            return genre.isEmpty ? const BrowseScreen() : GenreScreen(genre);
          },
        ),
        GoRoute(path: '/albums/:id', builder: (_, state) => AlbumScreen(state.pathParameters['id']!)),
        GoRoute(path: '/artists/:id', builder: (_, state) => ArtistScreen(state.pathParameters['id']!)),
        GoRoute(path: '/playlists/:id', builder: (_, state) => PlaylistScreen(state.pathParameters['id']!)),
      ],
    ),
    // They hand each other the email you typed.
    GoRoute(
      path: '/login',
      builder: (_, state) => LoginScreen(next: state.uri.queryParameters['redirect'], email: state.extra as String?),
    ),
    GoRoute(
      path: '/signup',
      builder: (_, state) => SignUpScreen(next: state.uri.queryParameters['redirect']),
    ),
    GoRoute(
      path: '/forgot-password',
      builder: (_, state) =>
          ForgotPasswordScreen(next: state.uri.queryParameters['redirect'], email: state.extra as String?),
    ),
    GoRoute(
      path: '/reset-password',
      builder: (_, state) =>
          ResetPasswordScreen(next: state.uri.queryParameters['redirect'], email: state.extra! as String),
    ),
    GoRoute(
      path: '/new-password',
      builder: (_, state) =>
          NewPasswordScreen(next: state.uri.queryParameters['redirect'], email: state.extra! as String),
    ),
    GoRoute(path: '/player', pageBuilder: (_, state) => _fromBelow(state, const PlayerScreen())),
    GoRoute(path: '/queue', pageBuilder: (_, state) => _fromBelow(state, const QueueScreen())),
    GoRoute(path: '/library/wrapped', pageBuilder: (_, state) => _fromBelow(state, const WrappedScreen())),
  ],
);

/// Tabs change without a movement: neither lies behind the other.
GoRoute _tab(String path, Widget screen) => GoRoute(
  path: path,
  pageBuilder: (_, state) => NoTransitionPage(key: state.pageKey, child: screen),
);

Page<void> _fromBelow(GoRouterState state, Widget screen) => CustomTransitionPage(
  key: state.pageKey,
  opaque: false, // What lies behind shows while you pull it down.
  child: screen,
  transitionDuration: const Duration(milliseconds: 300),
  reverseTransitionDuration: const Duration(milliseconds: 220),
  transitionsBuilder: (context, animation, _, child) => MediaQuery.disableAnimationsOf(context)
      ? child
      : SlideTransition(
          position: animation.drive(
            Tween(begin: const Offset(0, 1), end: Offset.zero).chain(CurveTween(curve: Curves.easeOutCubic)),
          ),
          child: child,
        ),
);
