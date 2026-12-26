import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets/basics.dart';
import '../widgets/head.dart';
import '../widgets/media.dart';

/// So the backend cuts months and days where you do.
int get _offset => DateTime.now().timeZoneOffset.inMinutes;

String statsPath(DateTime month) =>
    '/user/stats?month=${month.year}-${'${month.month}'.padLeft(2, '0')}&tzOffset=$_offset';
String wrappedPath(int year) => '/user/wrapped?year=$year&tzOffset=$_offset';

/// Your month in music.
class StatsScreen extends ConsumerStatefulWidget {
  const StatsScreen({super.key});

  @override
  ConsumerState<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends ConsumerState<StatsScreen> {
  /// The first day of it.
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);

  void _go(int by) => setState(() => _month = DateTime(_month.year, _month.month + by));

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now(), current = _month.year == now.year && _month.month == now.month;
    final path = statsPath(_month), name = '${months[_month.month - 1]} ${_month.year}';
    final answer = ref.watch(remote(path));
    return Screen(
      onRefresh: () => ref.refresh(remote(path).future),
      slivers: [
        box(
          PageHead(
            picture: const IconCover(LucideIcons.chartColumn, [brand500, accent600]),
            tint: brand950,
            badges: const [Chipped('Your month in music', color: brand400)],
            title: name,
            lines: [if (current) const Fact('So far this month')],
            actions: [
              IconTap(
                LucideIcons.chevronLeft,
                label: 'Previous month',
                area: 48,
                color: Colors.white,
                fill: const Color(0x14ffffff),
                onTap: () => _go(-1),
              ),
              IconTap(
                LucideIcons.chevronRight,
                label: 'Next month',
                area: 48,
                color: current ? neutral600 : Colors.white,
                fill: const Color(0x14ffffff),
                onTap: current ? null : () => _go(1),
              ),
              const WrappedLink(),
            ],
          ),
        ),
        box(
          top: 24,
          answer.show(
            what: 'your stats',
            bones: const SongBones(6),
            retry: () => ref.invalidate(remote(path)),
            builder: (data) => _body(data! as Json, name, current: current),
          ),
        ),
      ],
    );
  }

  Widget _body(Json stats, String name, {required bool current}) {
    int number(String what) => (stats[what] as num? ?? 0).toInt();
    // 1,284 stays exact, 12.9K doesn't have to.
    String short(String what) => number(what) < 10000 ? withCommas(number(what)) : formatNumber(number(what));
    if (number('plays') == 0 && number('skips') == 0) {
      return Blank(
        current ? 'Play some songs and your stats will start filling in.' : 'Try another month.',
        title: 'Nothing played in $name',
        icon: LucideIcons.chartColumn,
        action: current ? Pill('Discover music', onTap: () => open('/discover')) : null,
      );
    }
    final top = [
      for (final row in jsonList(stats['topTracks']))
        if (row['track'] is Json) (Track(row['track'] as Json), row['plays'] as int? ?? 0),
    ];
    final tracks = [for (final (track, _) in top) track], source = 'Your top songs · $name';
    final artists = jsonList(stats['topArtists']), languages = jsonList(stats['topLanguages']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 32,
      children: [
        Pairs(gap: 12, [
          _tile('Minutes listened', short('minutesListened')),
          _tile('Songs played', short('plays'), pluralize(number('skips'), 'skip')),
          _tile('Different songs', short('uniqueTracks')),
          _tile('Artists', short('uniqueArtists')),
        ]),
        if (top.isNotEmpty)
          Section(
            'Top songs',
            trailing: PlayAll(source: source, tracks: tracks, label: 'Play your top songs', size: 44),
            child: Column(
              spacing: 4,
              children: [
                for (final (i, (track, plays)) in top.indexed)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SongRow(track, index: i, onPlay: (t) => player.playFrom(source, t, tracks)),
                      Padding(
                        padding: const EdgeInsets.only(left: 97, bottom: 4),
                        child: Text(pluralize(plays, 'play'), style: text(12, color: brand400)),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        if (artists.isNotEmpty)
          Section(
            'Top artists',
            child: Shelf(
              children: [
                for (final (i, artist) in artists.indexed)
                  MediaCard(
                    title: '${i + 1}. ${artist['name']}',
                    subtitle: pluralize(artist['plays'] as int? ?? 0, 'play'),
                    image: artist['image'] as String?,
                    icon: LucideIcons.user,
                    round: true,
                    onTap: () => open('/artists/${artist['id']}'),
                  ),
              ],
            ),
          ),
        if (languages.isNotEmpty)
          Section(
            'Plays by language',
            child: Bars([
              for (final row in languages) (capitalized('${row['name']}'), row['plays'] as int? ?? 0),
            ], line: (plays) => pluralize(plays, 'play')),
          ),
      ],
    );
  }

  Widget _tile(String label, String value, [String? note]) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: surface,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: neutral800),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        Text(label, style: text(12, color: neutral400)),
        Text(value, style: display(26)),
        if (note != null) Text(note, style: text(12, color: neutral400)),
      ],
    ),
  );
}

/// To your year in music. Only in December: the year is nearly over then.
class WrappedLink extends StatelessWidget {
  const WrappedLink({super.key});

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    if (now.month != 12) return const SizedBox.shrink();
    return GhostPill(
      'Your ${now.year} Wrapped',
      icon: LucideIcons.sparkles,
      size: 14,
      height: 48,
      onTap: () => open('/library/wrapped'),
    );
  }
}

/// How much of each. The longest bar is as wide as the page.
class Bars extends StatelessWidget {
  const Bars(this.rows, {super.key, required this.line, this.lit = 0});
  final List<(String, int)> rows;
  final String Function(int value) line;

  /// The row that stands out.
  final int lit;

  @override
  Widget build(BuildContext context) {
    final most = rows.fold(1, (most, row) => row.$2 > most ? row.$2 : most);
    return Column(
      spacing: 14,
      children: [
        for (final (i, (name, value)) in rows.indexed)
          MergeSemantics(
            child: Column(
              spacing: 6,
              children: [
                Row(
                  spacing: 12,
                  children: [
                    Expanded(
                      child: Text(name, style: text(14, weight: FontWeight.w500)),
                    ),
                    Text(line(value), style: text(12, color: neutral300)),
                  ],
                ),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: ExcludeSemantics(
                    child: LinearProgressIndicator(
                      value: value / most,
                      minHeight: 8,
                      color: i == lit ? brand400 : neutral500,
                      backgroundColor: const Color(0x14ffffff),
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
