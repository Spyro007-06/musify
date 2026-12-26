import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart' hide RepeatMode;

import '../app.dart';
import '../models.dart';
import '../play_queue.dart';
import '../theme.dart';
import '../widgets/basics.dart';
import '../widgets/media.dart';
import '../widgets/swipe.dart';
import 'player.dart';
import 'settings.dart';

/// What comes next. Nothing you do here interrupts the song that plays.
class QueueScreen extends StatefulWidget {
  const QueueScreen({super.key});

  @override
  State<QueueScreen> createState() => _QueueScreenState();
}

class _QueueScreenState extends State<QueueScreen> {
  bool _editing = false;

  /// Their places in the queue, so only good until it moves.
  final _chosen = <QueueRef>{};
  Object? _place;

  void _change(void Function(PlayQueue queue) change) {
    _chosen.clear();
    player.edit(change);
  }

  @override
  Widget build(BuildContext context) => PullDown(
    child: Scaffold(
      backgroundColor: neutral950,
      body: SafeArea(
        child: ListenableBuilder(
          listenable: player,
          builder: (context, _) {
            final queue = player.queue;
            final next = queue.upcoming;
            final empty = queue.queued.isEmpty && next.isEmpty;
            if (empty) _editing = false;
            // The next song started meanwhile, and every place moved up by one.
            final place = (queue.index, queue.queued.length, queue.current?.id);
            if (place != _place) _chosen.clear();
            _place = place;
            // The list's own songs first, then the similar ones that were added behind it.
            final similar = next.indexWhere((t) => queue.recommended.contains(t.id));
            return Column(
              children: [
                _header(empty: empty),
                const Divider(height: 1, color: neutral800),
                Expanded(
                  child: CustomScrollView(
                    slivers: [
                      if (queue.current case final track?) ...[
                        _title('Now playing'),
                        SliverToBoxAdapter(child: _Now(track)),
                      ],
                      if (empty)
                        const SliverPadding(
                          padding: EdgeInsets.all(16),
                          sliver: SliverToBoxAdapter(
                            child: Blank(
                              'Use “Add to queue” on any song to line it up here',
                              title: 'Nothing up next',
                              icon: LucideIcons.listMusic,
                            ),
                          ),
                        ),
                      if (queue.queued.isNotEmpty) ...[
                        _title('Queued', icon: LucideIcons.listEnd),
                        _songs(queue.queued, queued: true),
                      ],
                      if (next.isNotEmpty) ...[
                        _title(
                          similar == 0
                              ? 'Next up: Recommended tracks'
                              : (queue.source ?? '').isEmpty
                              ? 'Next up'
                              : 'Next from: ${queue.source}',
                        ),
                        _songs(next, queued: false, similarFrom: similar),
                      ],
                      const SliverToBoxAdapter(child: SizedBox(height: 24)),
                    ],
                  ),
                ),
                const Divider(height: 1, color: neutral800),
                _editing ? _editBar() : _bar(),
              ],
            );
          },
        ),
      ),
    ),
  );

  Widget _header({required bool empty}) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 10, 6, 10),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(header: true, child: Text(_editing ? 'Edit queue' : 'Queue', style: display(20))),
              if ((player.queue.source ?? '').isNotEmpty)
                Text(
                  'Playing ${player.queue.source}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text(12, color: neutral400),
                ),
            ],
          ),
        ),
        if (player.queue.queued.isNotEmpty) _word('Clear', neutral400, () => _change((q) => q.clearQueued())),
        if (!empty)
          _word(_editing ? 'Done' : 'Edit', brand400, () {
            setState(() {
              _editing = !_editing;
              _chosen.clear();
            });
          }),
        IconTap(LucideIcons.x, label: 'Close queue', onTap: () => router.pop()),
      ],
    ),
  );

  Widget _word(String label, Color color, VoidCallback onTap) => Tap(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
      child: Text(
        label,
        style: text(13, weight: FontWeight.w600, color: color),
      ),
    ),
  );

  Widget _title(String title, {IconData? icon}) => SliverToBoxAdapter(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
      child: Row(
        spacing: 8,
        children: [
          if (icon != null) Icon(icon, size: 16, color: brand400),
          Expanded(
            child: Semantics(header: true, child: Text(title, style: display(14))),
          ),
        ],
      ),
    ),
  );

  Widget _songs(List<Track> songs, {required bool queued, int similarFrom = -1}) => SliverReorderableList(
    itemCount: songs.length,
    onReorderItem: (from, to) => _change((q) => q.move(queued: queued, from: from, to: to)),
    proxyDecorator: (child, _, _) => Material(color: neutral800, elevation: 6, child: child),
    itemBuilder: (context, i) => Column(
      key: ValueKey(i),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (i == similarFrom && i > 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
            child: Text('Next up: Recommended tracks', style: display(14)),
          ),
        _row((queued: queued, index: i), songs[i]),
      ],
    ),
  );

  Widget _row(QueueRef ref, Track track) {
    final chosen = _chosen.contains(ref);
    void choose() => setState(() => chosen ? _chosen.remove(ref) : _chosen.add(ref));
    return Swipe(
      onLeft: () => _change((q) => q.remove({ref})),
      behind: Container(
        padding: const EdgeInsets.only(right: 24),
        alignment: Alignment.centerRight,
        color: danger500,
        child: const Icon(LucideIcons.trash2, size: 20, color: Colors.white),
      ),
      child: Row(
        children: [
          Expanded(
            child: Tap(
              label: _editing ? 'Select ${track.title}' : 'Play ${track.title}, ${track.artistNames}',
              selected: _editing ? chosen : null,
              onTap: _editing ? choose : () => player.pick(ref),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 8, 8),
                child: Row(
                  spacing: 12,
                  children: [
                    if (_editing)
                      Icon(
                        chosen ? LucideIcons.circleCheckBig : LucideIcons.circle,
                        size: 20,
                        color: chosen ? brand400 : neutral500,
                      ),
                    Cover(track.artwork, size: 44),
                    Expanded(child: SongTitle(track)),
                  ],
                ),
              ),
            ),
          ),
          ReorderableDragStartListener(
            index: ref.index,
            child: Semantics(
              label: 'Reorder ${track.title}',
              child: const SizedBox.square(dimension: 48, child: Icon(LucideIcons.menu, size: 18, color: neutral500)),
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
    );
  }

  Widget _editBar() => Padding(
    padding: const EdgeInsets.all(12),
    child: Row(
      spacing: 12,
      children: [
        for (final (label, icon, change) in [
          ('Move up', LucideIcons.arrowUp, (PlayQueue q, Set<QueueRef> refs) => q.moveToTop(refs)),
          ('Remove', LucideIcons.trash2, (PlayQueue q, Set<QueueRef> refs) => q.remove(refs)),
        ])
          Expanded(
            child: GhostPill(
              label,
              icon: icon,
              size: 14,
              height: 48,
              onTap: _chosen.isEmpty
                  ? null
                  : () {
                      final refs = {..._chosen};
                      _change((q) => change(q, refs));
                    },
            ),
          ),
      ],
    ),
  );

  Widget _bar() {
    final queue = player.queue, fade = player.crossfade.inSeconds;
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        spacing: 8,
        children: [
          if (queue.shuffle)
            Tap(
              onTap: () => _change((q) => q.reshuffle()),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 11),
                decoration: BoxDecoration(color: const Color(0x0fffffff), borderRadius: BorderRadius.circular(99)),
                child: Text(
                  'Reshuffle',
                  textAlign: TextAlign.center,
                  style: text(12, weight: FontWeight.w600, color: neutral300),
                ),
              ),
            ),
          Row(
            spacing: 8,
            children: [
              _barButton('Shuffle', LucideIcons.shuffle, queue.shuffle, () => _change((q) => q.toggleShuffle())),
              _barButton(
                queue.repeat == RepeatMode.one ? 'Repeat one' : 'Repeat',
                queue.repeat == RepeatMode.one ? LucideIcons.repeat1 : LucideIcons.repeat,
                queue.repeat != RepeatMode.off,
                () => player.edit((q) => q.cycleRepeat()),
              ),
              _barButton(fade == 0 ? 'Crossfade' : 'Crossfade $fade s', LucideIcons.blend, fade > 0, _chooseCrossfade),
              // Counts down with the song.
              ValueListenableBuilder(
                valueListenable: player.position,
                builder: (_, _, _) => _barButton(
                  player.sleepAtEnd
                      ? 'End of track'
                      : player.sleepAt == null
                      ? 'Timer'
                      : '${player.sleepAt!.difference(DateTime.now()).inMinutes + 1} min',
                  LucideIcons.moon,
                  player.sleepAtEnd || player.sleepAt != null,
                  _chooseTimer,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _barButton(String label, IconData icon, bool on, VoidCallback onTap) {
    final color = on ? brand400 : neutral300;
    return Expanded(
      child: Tap(
        label: label,
        selected: on,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
          decoration: BoxDecoration(color: const Color(0x0fffffff), borderRadius: BorderRadius.circular(12)),
          child: Column(
            spacing: 4,
            children: [
              Icon(icon, size: 20, color: color),
              // At the largest text size "Crossfade" is wider than its button.
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  style: text(12, weight: FontWeight.w600, color: color),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _chooseTimer() {
    const icon = Icon(LucideIcons.moon, size: 20, color: neutral400);
    showSheet<void>(context, [
      const SheetHead(LucideIcons.moon, 'Sleep timer', 'Stop audio in'),
      for (final minutes in const [5, 15, 30, 45])
        SheetRow(icon, '$minutes minutes', () => player.sleep(after: Duration(minutes: minutes))),
      SheetRow(icon, '1 hour', () => player.sleep(after: const Duration(hours: 1))),
      SheetRow(icon, 'End of track', () => player.sleep(atEnd: true)),
      if (player.sleepAtEnd || player.sleepAt != null)
        SheetRow(const Icon(LucideIcons.x, size: 20, color: brand400), 'Turn off timer', player.sleep, color: brand400),
    ]);
  }

  void _chooseCrossfade() =>
      showSheet<void>(context, const [Padding(padding: EdgeInsets.fromLTRB(20, 4, 20, 0), child: CrossfadeSlider())]);
}

class _Now extends StatelessWidget {
  const _Now(this.track);
  final Track track;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
    child: Row(
      spacing: 12,
      children: [
        Cover(track.artwork, size: 44, icon: LucideIcons.disc3),
        Expanded(child: SongTitle(track, current: true, note: player.error)),
      ],
    ),
  );
}
