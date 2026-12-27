import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets/basics.dart';
import '../widgets/media.dart';
import 'player.dart';
import 'stats.dart';

/// Your year in music, one page after the other.
class WrappedScreen extends ConsumerWidget {
  const WrappedScreen({super.key});

  /// With fewer finished songs there is nothing true to say yet.
  static const _enough = 5;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final year = DateTime.now().year, path = wrappedPath(year);
    final close = IconTap(LucideIcons.x, label: 'Close Wrapped', color: Colors.white, onTap: () => router.pop());
    return PullDown(
      child: Scaffold(
        backgroundColor: neutral950,
        body: SafeArea(
          child: ref
              .watch(remote(path))
              .show(
                what: 'your Wrapped',
                retry: () => ref.invalidate(remote(path)),
                bones: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 16,
                    children: [
                      const Spinner(size: 28, color: brand400),
                      Text('Counting your $year…', style: text(14, color: neutral300)),
                      close,
                    ],
                  ),
                ),
                builder: (data) {
                  final stats = data! as Json, plays = stats['plays'] as int? ?? 0;
                  if (plays >= _enough) return _Story(slidesOf(stats, year), close);
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Blank(
                          "You've finished ${pluralize(plays, 'song')} in $year. Wrapped needs at least $_enough to "
                          'have something true to say.',
                          title: 'Not enough listening in $year yet',
                          icon: LucideIcons.sparkles,
                        ),
                        close,
                      ],
                    ),
                  );
                },
              ),
        ),
      ),
    );
  }
}

/// One page of the story.
class Slide {
  const Slide(
    this.eyebrow,
    this.value,
    this.label, {
    this.caption,
    this.cover,
    this.round = false,
    this.icon = LucideIcons.sparkles,
    this.items = const [],
    this.bars,
    this.glow = brand500,
  });

  /// What it's about, the big answer, and the line under that.
  final String eyebrow, value, label;
  final String? caption, cover;
  final bool round;
  final IconData icon;

  /// More of the same: a title, a line and a picture each.
  final List<(String, String, String?)> items;
  final Widget? bars;
  final Color glow;
}

String _times(int plays) => plays == 1 ? 'once' : '${withCommas(plays)} times';

/// 3 June, from 2026-06-03.
String _day(String day) {
  final [_, month, date] = day.split('-').map(int.parse).toList();
  return '$date ${months[month - 1]}';
}

List<Slide> slidesOf(Json stats, int year) {
  int number(Object? value) => (value as num? ?? 0).toInt();
  final minutes = number(stats['minutesListened']), plays = number(stats['plays']);
  final songs = [
    for (final row in jsonList(stats['topTracks']))
      if (row['track'] is Json) (Track(row['track'] as Json), number(row['plays'])),
  ];
  final artists = jsonList(stats['topArtists']), languages = jsonList(stats['topLanguages']);
  final byMonth = jsonList(stats['months']), peak = byMonth.where((m) => m['month'] == stats['peakMonth']).firstOrNull;
  String month(Json row) => months[int.parse('${row['month']}'.split('-').last) - 1];
  final first = stats['firstListen'], streak = stats['longestStreak'], fresh = stats['newArtists'];
  final heard = number(stats['uniqueArtists']), hours = (minutes / 60).round();
  final me = persona(stats);
  return [
    Slide(
      'Your year in music',
      '$year',
      'So far',
      cover: songs.firstOrNull?.$1.artwork,
      caption: first is String && first.compareTo('$year-01-01') > 0
          ? 'Counted from ${_day(first.substring(0, 10))}, when your listening history on Musify starts, up to today.'
          : 'Counted up to today. Only songs you finished count as plays.',
    ),
    Slide(
      'You listened for',
      withCommas(minutes),
      minutes == 1 ? 'minute' : 'minutes',
      icon: LucideIcons.clock,
      glow: info400,
      caption: [
        '${withCommas(plays)} songs finished, ${withCommas(number(stats['uniqueTracks']))} of them different.',
        if (minutes >= 120) "That's about ${withCommas(hours)} hours.",
      ].join(' '),
    ),
    if (songs.firstOrNull case (final track, final count))
      Slide(
        'Your top song',
        track.title,
        track.artistNames,
        cover: track.artwork,
        glow: warning400,
        caption: 'You played it ${_times(count)}.',
        items: [
          for (final (track, count) in songs.skip(1))
            (track.title, '${track.artistNames} · ${_times(count)}', track.artwork),
        ],
      ),
    if (artists.firstOrNull case final top?)
      Slide(
        'Your top artist',
        '${top['name']}',
        pluralize(number(top['plays']), 'play'),
        cover: top['image'] as String?,
        round: true,
        icon: LucideIcons.user,
        glow: danger400,
        items: [
          for (final artist in artists.skip(1))
            ('${artist['name']}', pluralize(number(artist['plays']), 'play'), artist['image'] as String?),
        ],
      ),
    if (languages.firstOrNull case final top?)
      Slide(
        'You listened mostly in',
        capitalized('${top['name']}'),
        '${(number(top['plays']) / plays * 100).round()}% of your songs',
        icon: LucideIcons.languages,
        glow: accent500,
        bars: Bars([
          for (final row in languages) (capitalized('${row['name']}'), number(row['plays'])),
        ], line: (value) => '${(value / plays * 100).round()}%'),
      ),
    if (peak != null)
      Slide(
        'Your biggest month',
        month(peak),
        '${withCommas(number(peak['minutes']))} minutes',
        icon: LucideIcons.calendar,
        caption: '${withCommas(number(peak['plays']))} songs finished that month.',
        bars: Bars(
          [for (final row in byMonth) (month(row), number(row['minutes']))],
          line: (value) => '${withCommas(value)} min',
          lit: byMonth.indexOf(peak),
        ),
      ),
    if (streak is Json)
      Slide(
        'Your longest streak',
        withCommas(number(streak['days'])),
        streak['days'] == 1 ? 'day' : 'days in a row',
        icon: LucideIcons.flame,
        glow: accent600,
        caption: streak['days'] == 1
            ? 'On ${_day('${streak['start']}')}.'
            : 'From ${_day('${streak['start']}')} to ${_day('${streak['end']}')}.',
      ),
    Slide(
      fresh == null ? 'You listened to' : 'You discovered',
      withCommas(number(fresh ?? heard)),
      '${fresh == null ? 'different' : 'new'} ${number(fresh ?? heard) == 1 ? 'artist' : 'artists'}',
      icon: LucideIcons.users,
      glow: info400,
      caption: fresh == null
          ? "Your history on Musify starts in $year, so there's no earlier year to tell which were new to you."
          : 'Of the ${withCommas(heard)} artists you heard, these were never in your history before $year.',
    ),
    Slide(
      'Your listening personality',
      me.title,
      me.line,
      glow: const Color(0xffe879f9),
      items: [for (final (title, detail) in me.traits) (title, detail, null)],
    ),
    Slide(
      'Your $year',
      '${withCommas(minutes)} min',
      '${pluralize(plays, 'song')} · ${pluralize(heard, 'artist')}',
      caption: me.title,
      items: [
        if (songs.firstOrNull case (final track, _)) (track.title, 'Top song', track.artwork),
        if (artists.firstOrNull case final top?) ('${top['name']}', 'Top artist', top['image'] as String?),
        if (languages.firstOrNull case final top?) (capitalized('${top['name']}'), 'Top language', null),
        if (peak != null) (month(peak), 'Biggest month', null),
      ],
    ),
  ];
}

/// Who you are as a listener, from the year's real numbers. The website's rules (frontend/lib/wrapped/persona.ts).
({String title, String line, List<(String, String)> traits}) persona(Json stats) {
  int number(Object? value) => (value as num? ?? 0).toInt();
  final plays = number(stats['plays']), day = stats['timeOfDay'] as Json? ?? const {};
  final songs = number(stats['uniqueTracks']), languages = jsonList(stats['topLanguages']);
  final artist = jsonList(stats['topArtists']).firstOrNull, language = languages.firstOrNull;
  int share(Object? part) => plays == 0 ? 0 : (number(part) / plays * 100).round();
  final part = const [
    'morning',
    'afternoon',
    'evening',
    'night',
  ].reduce((best, part) => number(day[part]) > number(day[best]) ? part : best);
  final (title, line) = switch (part) {
    'morning' => ('The Early Riser', 'Your days start with a song (5 am–noon).'),
    'afternoon' => ('The Daydreamer', 'Your afternoons have a soundtrack (noon–5 pm).'),
    'evening' => ('The Golden-Hour Listener', 'Evenings are when you press play (5–9 pm).'),
    _ => ('The Night Owl', 'Your music comes alive after dark (9 pm–5 am).'),
  };
  final replays = plays / (songs == 0 ? 1 : songs);
  return (
    title: title,
    line: line,
    traits: [
      replays >= 2
          ? ('Repeat lover', '${replays.toStringAsFixed(1)} plays per song')
          : ('Explorer', '${withCommas(songs)} different songs'),
      if (language != null && share(language['plays']) >= 80)
        ('${capitalized('${language['name']}')} to the core', '${share(language['plays'])}% of your songs')
      else if (languages.length >= 3)
        ('Multilingual', '${languages.length} languages'),
      artist != null && share(artist['plays']) >= 15
          ? ('${artist['name']} loyalist', '${share(artist['plays'])}% of your plays')
          : ('Artist hopper', '${withCommas(number(stats['uniqueArtists']))} artists'),
    ],
  );
}

class _Story extends StatefulWidget {
  const _Story(this.slides, this.close);
  final List<Slide> slides;
  final Widget close;

  @override
  State<_Story> createState() => _StoryState();
}

class _StoryState extends State<_Story> {
  final _pages = PageController();
  int _at = 0;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _go(int by) => MediaQuery.disableAnimationsOf(context)
      ? _pages.jumpToPage(_at + by)
      : unawaited(
          _pages.animateToPage(_at + by, duration: const Duration(milliseconds: 300), curve: Curves.easeOutCubic),
        );

  @override
  Widget build(BuildContext context) {
    final last = widget.slides.length - 1;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 500),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [widget.slides[_at].glow.withValues(alpha: .3), Colors.transparent],
        ),
      ),
      child: Column(
        children: [
          Row(
            children: [
              const SizedBox(width: 16),
              Expanded(
                child: Semantics(
                  label: 'Page ${_at + 1} of ${last + 1}',
                  child: Row(
                    spacing: 4,
                    children: [
                      for (var i = 0; i <= last; i++)
                        Expanded(
                          child: Container(
                            height: 3,
                            decoration: BoxDecoration(
                              color: i <= _at ? Colors.white : const Color(0x40ffffff),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              widget.close,
            ],
          ),
          Expanded(
            child: PageView(
              controller: _pages,
              onPageChanged: (at) => setState(() => _at = at),
              children: [for (final slide in widget.slides) _page(slide)],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                IconTap(
                  LucideIcons.chevronLeft,
                  label: 'Previous page',
                  area: 48,
                  color: _at == 0 ? neutral600 : Colors.white,
                  fill: const Color(0x14ffffff),
                  onTap: _at == 0 ? null : () => _go(-1),
                ),
                if (_at < last)
                  IconTap(
                    LucideIcons.chevronRight,
                    label: 'Next page',
                    area: 48,
                    color: Colors.black,
                    fill: Colors.white,
                    onTap: () => _go(1),
                  )
                else
                  Pill('Done', fill: Colors.white, height: 48, onTap: () => router.pop()),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _page(Slide slide) => LayoutBuilder(
    builder: (context, space) => SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: space.maxHeight - 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Cover(slide.cover, size: 144, radius: 16, round: slide.round, icon: slide.icon),
            const SizedBox(height: 24),
            Text(
              slide.eyebrow.toUpperCase(),
              style: text(13, weight: FontWeight.w600, color: brand300).copyWith(letterSpacing: 2),
            ),
            const SizedBox(height: 8),
            Semantics(
              header: true,
              child: Text(slide.value, style: display(slide.value.length > 14 ? 32 : 52, height: 1.1)),
            ),
            const SizedBox(height: 6),
            Text(slide.label, style: text(18, color: neutral200)),
            if (slide.caption != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(slide.caption!, style: text(14, color: neutral300)),
              ),
            if (slide.bars != null) Padding(padding: const EdgeInsets.only(top: 24), child: slide.bars),
            const SizedBox(height: 16),
            for (final (title, line, picture) in slide.items)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  spacing: 12,
                  children: [
                    Cover(picture, size: 48, round: slide.round, icon: slide.icon),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title, style: text(14, weight: FontWeight.w600)),
                          Text(line, style: text(12, color: neutral300)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    ),
  );
}
