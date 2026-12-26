import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../app.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets/basics.dart';
import '../widgets/media.dart';

const _taste = '/user/preferences';
const _languages = [
  'Hindi', 'English', 'Punjabi', 'Tamil', 'Telugu', 'Spanish', 'Korean', 'Bengali', 'Malayalam', 'Kannada', //
  'Marathi', 'Gujarati',
];

/// Saves what you like. The backend empties every list that it isn't sent, so the others go along as they are.
Future<void> _saveTaste(Map<String, Set<String>> changes) async {
  final now = await api.get(_taste) as Json? ?? {};
  await api.post(_taste, {
    for (final list in const [
      'favouriteLanguages',
      'favouriteAlbums',
      'favouriteArtists',
      'favouriteGenres',
      'favouriteMoods',
    ])
      list: changes[list]?.toList() ?? now[list] ?? const <String>[],
  });
  // Nearly every list looks different now.
  forgetAnswers();
}

/// Saved in small letters, by the website too.
Set<String> _saved(Json? taste, String list) => {
  if (taste?[list] case final List<dynamic> all)
    for (final word in all) '$word'.toLowerCase(),
};

/// Chips that can all be on at once.
class _Pick extends StatelessWidget {
  const _Pick(this.words, this.chosen, this.onChange);
  final List<String> words;
  final Set<String> chosen;
  final VoidCallback? onChange;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final word in words)
        Choice(
          word,
          chosen: chosen.contains(word.toLowerCase()),
          onTap: onChange == null
              ? null
              : () {
                  final name = word.toLowerCase();
                  chosen.contains(name) ? chosen.remove(name) : chosen.add(name);
                  onChange!();
                },
        ),
    ],
  );
}

/// The languages that the whole app keeps to.
void chooseLanguages(BuildContext context) => showSheet<void>(context, const [_LanguageSheet()]);

class _LanguageSheet extends ConsumerStatefulWidget {
  const _LanguageSheet();

  @override
  ConsumerState<_LanguageSheet> createState() => _LanguageSheetState();
}

class _LanguageSheetState extends ConsumerState<_LanguageSheet> with Sending {
  Set<String>? _chosen;

  Future<void> _save(Set<String> chosen) => send(() async {
    await _saveTaste({'favouriteLanguages': chosen});
    final names = _languages.where((name) => chosen.contains(name.toLowerCase()));
    toast(names.isEmpty ? 'Language filter cleared.' : 'Now showing ${names.join(', ')} only.', kind: Tone.success);
    if (mounted) Navigator.pop(context);
  });

  @override
  Widget build(BuildContext context) => Column(
    children: [
      const SheetHead(LucideIcons.languages, 'Languages', 'Show only these languages. Applies across the whole app.'),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
        child: Fetch(
          _taste,
          what: 'your languages',
          bones: const Center(child: Spinner(size: 24, color: brand400)),
          builder: (data) {
            final chosen = _chosen ??= _saved(data as Json?, 'favouriteLanguages');
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 16,
              children: [
                if (error case final error?) Notice(error),
                _Pick(_languages, chosen, busy ? null : () => setState(() {})),
                Pill('Save', busy: busy, height: 48, onTap: () => _save(chosen)),
              ],
            );
          },
        ),
      ),
    ],
  );
}

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: api,
    builder: (context, _) => Screen(
      slivers: [
        box(const PageTitle('Settings', subtitle: 'Your sound, your taste and your account.')),
        box(top: 32, const Section('Audio & Playback', child: _Sound())),
        box(
          top: 40,
          Section(
            'Music Preferences',
            subtitle: 'These shape your recommendations',
            child: Fetch(
              _taste,
              what: 'your preferences',
              bones: const SongBones(4),
              builder: (data) => _TasteForm(data as Json?),
            ),
          ),
        ),
        if (api.user case final user?) box(top: 40, Section('Account', child: _Account(user))),
      ],
    ),
  );
}

class _Sound extends StatelessWidget {
  const _Sound();

  static const _qualities = {
    0: ('Auto', '320 kbps, or less when the phone asks: with Data Saver on, or on a slow connection.'),
    320: ('320 kbps', 'The best quality: about 150 MB an hour.'),
    160: ('160 kbps', 'About 75 MB an hour, half the data of 320.'),
    96: ('96 kbps', 'The data saver: about 45 MB an hour.'),
  };

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: player,
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final MapEntry(key: kbps, value: (name, line)) in _qualities.entries)
          Tap(
            selected: player.quality == kbps,
            onTap: () => player.quality = kbps,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                spacing: 14,
                children: [
                  Icon(
                    player.quality == kbps ? LucideIcons.circleCheckBig : LucideIcons.circle,
                    size: 20,
                    color: player.quality == kbps ? brand400 : neutral500,
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(name, style: text(15, weight: FontWeight.w500)),
                        Text(line, style: text(12, color: neutral400)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 4),
        Text(
          "A song that keeps stalling steps down a level so it doesn't stutter. Changes apply from the next song.",
          style: text(12, color: neutral400),
        ),
        const SizedBox(height: 20),
        const CrossfadeSlider(),
      ],
    ),
  );
}

/// How long songs blend.
class CrossfadeSlider extends StatelessWidget {
  const CrossfadeSlider({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: player,
    builder: (context, _) {
      final seconds = player.crossfade.inSeconds;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('Crossfade', style: display(18))),
              Text(
                seconds == 0 ? 'Off' : '$seconds s',
                style: text(14, weight: FontWeight.w600, color: brand400),
              ),
            ],
          ),
          Text(
            'Blend the end of each song into the next. Even with crossfade off there is no gap between tracks.',
            style: text(12, color: neutral400),
          ),
          Semantics(
            label: 'Crossfade',
            child: Slider(
              value: seconds.toDouble(),
              max: 12,
              divisions: 12,
              semanticFormatterCallback: (value) => value == 0 ? 'Off' : '${value.round()} seconds',
              onChanged: (value) => player.crossfade = Duration(seconds: value.round()),
            ),
          ),
        ],
      );
    },
  );
}

class _TasteForm extends StatefulWidget {
  const _TasteForm(this.saved);
  final Json? saved;

  @override
  State<_TasteForm> createState() => _TasteFormState();
}

class _TasteFormState extends State<_TasteForm> with Sending {
  static const _lists = {
    'favouriteGenres': (
      'Favourite Genres',
      [
        'Pop', 'Rock', 'Hip-Hop', 'Rap', 'Indie', 'Bollywood', 'EDM', 'Electronic', 'Acoustic', 'Classical', 'Jazz', //
        'R&B', 'Metal', 'Lo-Fi', 'Synthwave', 'K-Pop', 'Folk', 'Dance', 'Soul',
      ],
    ),
    'favouriteLanguages': ('Preferred Languages', _languages),
    'favouriteMoods': (
      'Favourite Moods & Vibes',
      [
        'Chill', 'Energetic', 'Focus', 'Workout', 'Late Night', 'Romantic', 'Party', 'Acoustic', 'Driving', //
        'Melancholy', 'Mellow', 'Upbeat',
      ],
    ),
  };

  late final _chosen = {for (final list in _lists.keys) list: _saved(widget.saved, list)};

  /// The button on top changes the languages too.
  @override
  void didUpdateWidget(_TasteForm old) {
    super.didUpdateWidget(old);
    const list = 'favouriteLanguages';
    final now = _saved(widget.saved, list);
    if (!setEquals(now, _saved(old.saved, list))) _chosen[list] = now;
  }

  Future<void> _save() => send(() async {
    await _saveTaste(_chosen);
    toast('Music preferences updated! Recommendations have been refreshed.', kind: Tone.success);
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 12,
    children: [
      for (final MapEntry(key: list, value: (title, words)) in _lists.entries) ...[
        Text(title, style: text(14, weight: FontWeight.w600)),
        _Pick(words, _chosen[list]!, busy ? null : () => setState(() {})),
        const SizedBox(height: 4),
      ],
      if (error case final error?) Notice(error),
      Pill('Save Preferences', busy: busy, height: 48, onTap: _save),
    ],
  );
}

class _Account extends StatefulWidget {
  const _Account(this.user);
  final User user;

  @override
  State<_Account> createState() => _AccountState();
}

class _AccountState extends State<_Account> with Sending {
  late final _name = TextEditingController(text: widget.user.displayName);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) return setState(() => error = 'Type the name to show.');
    await send(() async {
      await api.put('/user/profile', {'displayName': name});
      await api.updateUser({'displayName': name});
      toast('Profile updated successfully!', kind: Tone.success);
    });
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 16,
    children: [
      if (error case final error?) Notice(error),
      Field('Display name', _name, max: 60, enabled: !busy, onDone: _save),
      Pill('Save name', busy: busy, height: 48, onTap: _save),
      for (final (label, value) in [
        ('Email', widget.user.email),
        ('Username', widget.user.username),
        ('App version', version),
      ])
        if (value != null)
          Row(
            spacing: 16,
            children: [
              Text(label, style: text(14, color: neutral400)),
              Expanded(
                child: Text(value, textAlign: TextAlign.end, style: text(14)),
              ),
            ],
          ),
      Text(
        'To change your photo, password or phone notifications, open Settings on the website.',
        style: text(12, color: neutral400),
      ),
    ],
  );
}
