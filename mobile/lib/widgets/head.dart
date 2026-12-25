import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../theme.dart';
import 'basics.dart';

/// The top of an album, an artist or a playlist, in the light of its cover.
class PageHead extends StatelessWidget {
  const PageHead({
    super.key,
    required this.picture,
    this.glow,
    this.tint = neutral900,
    this.badges = const [],
    required this.title,
    this.description,
    this.lines = const [],
    this.actions = const [],
  });

  final Widget picture;

  /// The cover whose colours show behind everything.
  final String? glow;
  final Color tint;
  final List<Widget> badges;
  final String title;
  final String? description;

  /// Facts under the title, with dots between them.
  final List<Widget> lines;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(24),
      border: Border.all(color: const Color(0x1affffff)),
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [tint, Color.lerp(tint, Colors.black, .6)!],
      ),
    ),
    child: Stack(
      alignment: Alignment.topCenter,
      children: [
        if (glow != null)
          Positioned.fill(
            child: RepaintBoundary(
              child: Opacity(
                opacity: .3,
                child: ImageFiltered(
                  imageFilter: ImageFilter.blur(sigmaX: 40, sigmaY: 40, tileMode: TileMode.clamp),
                  // Blurred beyond recognition, so a small picture will do.
                  child: FittedBox(fit: BoxFit.cover, child: Cover(glow, size: 50, radius: 0)),
                ),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              picture,
              const SizedBox(height: 20),
              if (badges.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: badges),
                ),
              Semantics(
                header: true,
                child: Text(
                  title,
                  textAlign: TextAlign.center,
                  style: display(28, weight: FontWeight.w800, height: 1.15),
                ),
              ),
              if ((description ?? '').isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    description!,
                    textAlign: TextAlign.center,
                    style: text(13, color: neutral400),
                  ),
                ),
              if (lines.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Wrap(
                    spacing: 8,
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      for (final (i, line) in lines.indexed) ...[
                        if (i > 0)
                          ExcludeSemantics(
                            child: Text('•', style: text(13, color: neutral500)),
                          ),
                        line,
                      ],
                    ],
                  ),
                ),
              if (actions.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 20),
                  child: Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: actions,
                  ),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// A small label in a line of facts.
class Fact extends StatelessWidget {
  const Fact(this.words, {super.key, this.color = neutral300});
  final String words;
  final Color color;

  @override
  Widget build(BuildContext context) => Text(
    words,
    style: text(13, weight: FontWeight.w500, color: color),
  );
}

class Chipped extends StatelessWidget {
  const Chipped(this.words, {super.key, this.icon, this.color = neutral300});
  final String words;
  final IconData? icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .1),
      borderRadius: BorderRadius.circular(99),
      border: Border.all(color: color.withValues(alpha: .2)),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        if (icon != null) Icon(icon, size: 13, color: color),
        Flexible(
          child: Text(
            words,
            style: text(12, weight: FontWeight.w600, color: color),
          ),
        ),
      ],
    ),
  );
}

/// The cover of a list that has none of its own.
class IconCover extends StatelessWidget {
  const IconCover(this.icon, this.colors, {super.key, this.size = 160, this.color = Colors.white});
  final IconData icon;
  final List<Color> colors;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(size > 80 ? 16 : 12),
      gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors),
    ),
    child: Icon(icon, size: size / 2, color: color),
  );
}

/// A page's bones: the head, then rows.
class PageBones extends StatelessWidget {
  const PageBones({super.key, this.round = false, required this.rows});
  final bool round;
  final Widget rows;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 28,
    children: [
      Pulse(
        child: Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(color: neutral900, borderRadius: BorderRadius.circular(24)),
          child: Column(
            spacing: 16,
            children: [
              Bone(width: 168, height: 168, radius: round ? 99 : 16),
              const Bone(width: 200, height: 28),
              const Bone(width: 140, height: 14),
              const Bone(width: 180, height: 48, radius: 99),
            ],
          ),
        ),
      ),
      rows,
    ],
  );
}
