import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets/basics.dart';
import '../widgets/head.dart';
import '../widgets/media.dart';
import '../widgets/playlists.dart';

/// Playlists made from a sentence, and songs for a mood.
class AiScreen extends StatelessWidget {
  const AiScreen({super.key});

  @override
  Widget build(BuildContext context) => Screen(
    slivers: [
      box(
        const Align(
          alignment: Alignment.centerLeft,
          child: Chipped('AI Creator', icon: LucideIcons.wandSparkles, color: brand400),
        ),
      ),
      box(
        top: 12,
        const PageTitle(
          'AI Playlist Generator',
          subtitle:
              'Craft custom playlists on the fly from natural descriptions, themes, or musical memories. They are '
              'saved to your library.',
        ),
      ),
      box(top: 24, const _Generator()),
      box(
        top: 40,
        const Section(
          'Mood & Vibe Recommendations',
          subtitle: 'AI-suggested tracks matching your state of mind',
          child: _Suggestions(),
        ),
      ),
    ],
  );
}

class _Generator extends StatefulWidget {
  const _Generator();

  @override
  State<_Generator> createState() => _GeneratorState();
}

class _GeneratorState extends State<_Generator> with Sending {
  static const _examples = [
    'Chill Hindi songs for late-night drives',
    'Energetic workout music for gym sessions',
    'Romantic acoustic songs from the 2000s',
    'Lofi beats for coding and deep focus',
    'Songs like Anirudh Ravichander',
  ];

  final _prompt = TextEditingController(), _name = TextEditingController();

  /// What came of it: a playlist, or a message when the words said nothing about music.
  Json? _made;

  @override
  void dispose() {
    _prompt.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _generate() async {
    final prompt = _prompt.text.trim(), name = _name.text.trim();
    if (prompt.isEmpty) return setState(() => error = 'Describe what you want to hear first.');
    FocusManager.instance.primaryFocus?.unfocus();
    await send(() async {
      final made = await api.post('/ai/playlist/generate', {
        'prompt': prompt,
        if (name.isNotEmpty) 'playlistName': name,
      });
      if (made['playlistId'] != null) playlistsChanged();
      if (mounted) return setState(() => _made = made as Json);
      // On another tab by now.
      if (made['playlistId'] case final String id) {
        toast(
          '"${made['title']}" is ready.',
          kind: Tone.success,
          action: 'Open',
          onAction: () => open(playlistPath(id)),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_made case {'playlistId': final String id, 'title': final title, 'trackCount': final count}) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          const Align(
            alignment: Alignment.centerLeft,
            child: Chipped('Playlist Created & Saved', icon: LucideIcons.circleCheck, color: brand400),
          ),
          Semantics(liveRegion: true, child: Text('$title', style: display(24))),
          Text(
            '${pluralize(count as int? ?? 0, 'track')}, saved in your library. You can play, change or share it anytime.',
            style: text(13, color: neutral300),
          ),
          Pill('Open Playlist', icon: LucideIcons.listMusic, height: 48, onTap: () => open(playlistPath(id))),
          GhostPill(
            'Generate Another',
            size: 14,
            height: 48,
            onTap: () => setState(() {
              _made = null;
              _prompt.clear();
              _name.clear();
            }),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        if (error case final error?) Notice(error),
        if (_made case final made?)
          Notice(
            '${made['message'] ?? 'No recognizable signal detected.'} Try naming a mood, a genre, a language, an era '
            'or an artist.',
            color: warning400,
          ),
        Field(
          'Your Prompt',
          _prompt,
          placeholder: 'e.g. 90s upbeat pop dance tracks for a road trip with friends...',
          lines: 3,
          max: 300,
          enabled: !busy,
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Text('Try an example prompt:', style: text(12, color: neutral400)),
            for (final example in _examples)
              Tap(
                onTap: busy ? null : () => setState(() => _prompt.text = example),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 40),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                  decoration: BoxDecoration(color: const Color(0x12ffffff), borderRadius: BorderRadius.circular(20)),
                  child: Text(example, style: text(13, color: neutral200)),
                ),
              ),
          ],
        ),
        Field(
          'Playlist Name (optional)',
          _name,
          placeholder: 'Leave blank to auto-generate a title',
          max: 100,
          enabled: !busy,
        ),
        Pill(
          busy ? 'Curating & Generating...' : 'Generate Playlist',
          icon: LucideIcons.wandSparkles,
          busy: busy,
          height: 48,
          onTap: _generate,
        ),
      ],
    );
  }
}

class _Suggestions extends ConsumerStatefulWidget {
  const _Suggestions();

  @override
  ConsumerState<_Suggestions> createState() => _SuggestionsState();
}

class _SuggestionsState extends ConsumerState<_Suggestions> {
  static const _all = 'All Vibes';
  static const _moods = [_all, 'Chill', 'Energetic', 'Late Night', 'Focus', 'Workout', 'Romantic', 'Acoustic'];

  String _mood = _all;

  @override
  Widget build(BuildContext context) {
    final mood = _mood == _all ? '' : '?mood=${Uri.encodeQueryComponent(_mood.toLowerCase())}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final mood in _moods) Choice(mood, chosen: mood == _mood, onTap: () => setState(() => _mood = mood)),
          ],
        ),
        Fetch(
          '/ai/recommendations$mood',
          what: 'recommendations',
          bones: const SongBones(5),
          builder: (data) {
            // One song each, and each has to be asked for.
            final all = [for (final item in jsonList(data).take(10)) _Suggestion(item)];
            return all.isEmpty
                ? const Blank('No recommendations found for this mood. Try choosing another vibe above.')
                : Column(spacing: 8, children: all);
          },
        ),
      ],
    );
  }
}

/// A song that the backend picked, how well it fits and why.
class _Suggestion extends ConsumerWidget {
  const _Suggestion(this.item);
  final Json item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final answer = ref.watch(remote('/music/tracks/${Uri.encodeComponent('${item['trackId']}')}'));
    if (answer.value is! Json) return answer.isLoading ? const SongBones(1) : const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SongRow(Track(answer.value! as Json), onPlay: (track) => player.playFrom('AI picks', track, [track])),
        Padding(
          padding: const EdgeInsets.fromLTRB(64, 0, 12, 4),
          child: Text(
            '${((item['score'] as num? ?? 0) * 100).round()}% match · ${item['reason'] ?? ''}',
            style: text(12, color: accent300),
          ),
        ),
      ],
    );
  }
}
