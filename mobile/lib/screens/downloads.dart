import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../models.dart';
import '../widgets/basics.dart';
import '../widgets/media.dart';

/// Songs saved on this phone. Needs neither a connection nor a login.
class DownloadsScreen extends StatelessWidget {
  const DownloadsScreen({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: downloads,
    builder: (context, _) {
      final songs = downloads.songs;
      return Screen(
        slivers: [
          box(
            PageTitle(
              'Downloads',
              subtitle: '${pluralize(songs.length, 'song')} · saved in Musify, no data used',
              trailing: songs.isEmpty ? null : PlayAll(source: 'Downloads', tracks: songs, label: 'Play all downloads'),
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 20)),
          if (songs.isEmpty)
            box(
              const Blank(
                'Tap the download icon on any song and choose “Save in Musify”. Saved songs play straight from your '
                'phone: no data used, no buffering on a weak connection.',
                title: 'No downloads yet',
                icon: LucideIcons.download,
              ),
            )
          else
            songList(songs, (track) => player.playFrom('Downloads', track, songs)),
        ],
      );
    },
  );
}
