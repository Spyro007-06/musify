import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../app.dart';
import '../models.dart';
import '../theme.dart';

/// Anything you can tap. It dims while pressed, as on the website.
class Tap extends StatefulWidget {
  const Tap({
    super.key,
    required this.child,
    required this.onTap,
    this.onLongPress,
    this.label,
    this.selected,
    this.buzz = false,
  });

  final Widget child;
  final VoidCallback? onTap, onLongPress;

  /// What TalkBack says. Without it, TalkBack reads the texts inside.
  final String? label;
  final bool? selected;

  /// A light vibration, for what starts or stops music.
  final bool buzz;

  @override
  State<Tap> createState() => _TapState();
}

class _TapState extends State<Tap> {
  bool _pressed = false;

  void _tap() {
    if (widget.buzz) HapticFeedback.lightImpact();
    widget.onTap!();
  }

  @override
  Widget build(BuildContext context) {
    final onTap = widget.onTap == null ? null : _tap;
    return Semantics(
      container: true,
      button: true,
      enabled: onTap != null,
      selected: widget.selected,
      label: widget.label,
      excludeSemantics: widget.label != null,
      onTap: onTap,
      onLongPress: widget.onLongPress,
      child: InkWell(
        onTap: onTap,
        onLongPress: widget.onLongPress,
        onHighlightChanged: (on) => setState(() => _pressed = on),
        excludeFromSemantics: true,
        focusColor: brand400.withValues(alpha: .15),
        hoverColor: Colors.transparent,
        child: AnimatedOpacity(
          opacity: _pressed ? .7 : 1,
          duration: const Duration(milliseconds: 100),
          child: widget.child,
        ),
      ),
    );
  }
}

/// An icon to tap, on an area big enough for a thumb.
class IconTap extends StatelessWidget {
  const IconTap(
    this.icon, {
    super.key,
    required this.label,
    required this.onTap,
    this.size = 20,
    this.color = neutral400,
    this.fill,
    this.selected,
    this.busy = false,
    this.buzz = false,
    this.area = 44,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final double size, area;
  final Color color;

  /// A round button of this colour behind the icon.
  final Color? fill;
  final bool? selected;
  final bool busy, buzz;

  @override
  Widget build(BuildContext context) => Tap(
    label: label,
    onTap: onTap,
    selected: selected,
    buzz: buzz,
    child: Container(
      width: area,
      height: area,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: fill, shape: BoxShape.circle),
      child: Opacity(
        opacity: onTap == null ? .4 : 1,
        child: busy ? Spinner(size: size, color: color) : Icon(icon, size: size, color: color),
      ),
    ),
  );
}

class Spinner extends StatelessWidget {
  const Spinner({super.key, this.size = 16, this.color = neutral400});
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CircularProgressIndicator(strokeWidth: size / 9, color: color, strokeCap: StrokeCap.round),
  );
}

/// A button with words in it.
class Pill extends StatelessWidget {
  const Pill(
    this.label, {
    super.key,
    required this.onTap,
    this.icon,
    this.fill = brand500,
    this.color = Colors.black,
    this.border,
    this.size = 14,
    this.height = 44,
    this.busy = false,
    this.buzz = false,
    this.spoken,
  });

  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final Color fill, color;
  final Color? border;
  final double size, height;
  final bool busy, buzz;

  /// What TalkBack says instead of [label].
  final String? spoken;

  @override
  Widget build(BuildContext context) => Tap(
    label: spoken ?? label,
    onTap: busy ? null : onTap,
    buzz: buzz,
    child: Opacity(
      opacity: onTap == null || busy ? .5 : 1,
      child: Container(
        constraints: BoxConstraints(minHeight: height),
        padding: EdgeInsets.symmetric(horizontal: size * 1.5, vertical: 6),
        decoration: ShapeDecoration(
          color: fill,
          shape: StadiumBorder(side: border == null ? BorderSide.none : BorderSide(color: border!)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: 8,
          children: [
            if (busy)
              Spinner(size: size + 2, color: color)
            else if (icon != null)
              Icon(icon, size: size + 4, color: color),
            Flexible(
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: text(size, weight: FontWeight.w700, color: color),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Quiet pill on the dark background.
class GhostPill extends Pill {
  const GhostPill(
    super.label, {
    super.key,
    required super.onTap,
    super.icon,
    super.size = 12,
    super.height = 40,
    super.busy,
    super.spoken,
  }) : super(fill: const Color(0x14ffffff), color: Colors.white, border: const Color(0x1affffff));
}

/// A cover or photo, or [icon] when there is none.
class Cover extends StatelessWidget {
  const Cover(
    this.url, {
    super.key,
    required this.size,
    this.radius = 6,
    this.round = false,
    this.icon = LucideIcons.music2,
  });

  final String? url;

  /// The side it is shown at. Only decides how sharp a picture is loaded when the space around it sets the size.
  final double size;
  final double radius;
  final bool round;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final pixels = (size * MediaQuery.devicePixelRatioOf(context)).round();
    final online = coverAddress(url, pixels), original = coverAddress(url, 500);
    final address = online == null ? null : downloads.cover(url) ?? online;
    final empty = ColoredBox(
      color: neutral800,
      child: Center(
        child: FractionallySizedBox(
          widthFactor: .34,
          heightFactor: .34,
          child: FittedBox(child: Icon(icon, color: neutral600)),
        ),
      ),
    );
    Widget load(Uri from, Widget failed) => CachedNetworkImage(
      imageUrl: '$from',
      fit: BoxFit.cover,
      memCacheWidth: pixels,
      fadeInDuration: const Duration(milliseconds: 200),
      fadeOutDuration: Duration.zero,
      placeholder: (_, _) => const ColoredBox(color: neutral800),
      errorWidget: (_, _, _) => failed,
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(round ? 999 : radius),
      child: SizedBox.square(
        dimension: size,
        child: switch (address) {
          null => empty,
          Uri(scheme: 'file') => Image.file(
            File.fromUri(address),
            fit: BoxFit.cover,
            cacheWidth: pixels,
            excludeFromSemantics: true,
            errorBuilder: (_, _, _) => empty,
          ),
          // JioSaavn lacks some sizes of some covers, so the original is tried after the one that fits.
          _ => load(address, original == null || original == address ? empty : load(original, empty)),
        },
      ),
    );
  }
}

/// A grey shape where something is still loading.
class Bone extends StatelessWidget {
  const Bone({super.key, this.width, this.height, this.radius = 6});
  final double? width, height;
  final double radius;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: height,
    decoration: BoxDecoration(color: neutral800, borderRadius: BorderRadius.circular(radius)),
  );
}

/// Lets [Bone]s breathe while they wait.
class Pulse extends StatefulWidget {
  const Pulse({super.key, required this.child});
  final Widget child;

  @override
  State<Pulse> createState() => _PulseState();
}

class _PulseState extends State<Pulse> with SingleTickerProviderStateMixin {
  late final _beat = AnimationController(vsync: this, duration: const Duration(seconds: 1), lowerBound: .5)
    ..repeat(reverse: true);

  @override
  void dispose() {
    _beat.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Loading',
    excludeSemantics: true,
    child: FadeTransition(opacity: _beat, child: widget.child),
  );
}

/// A sentence in a coloured box: what went wrong, or what to know.
class Notice extends StatelessWidget {
  const Notice(this.message, {super.key, this.color = danger400});
  final String message;
  final Color color;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: .2)),
      ),
      child: Text(message, style: text(14, color: Color.lerp(color, Colors.white, .4)!)),
    ),
  );
}

/// Something that is sent off: busy meanwhile, and then done or with an [error] to show.
mixin Sending<W extends StatefulWidget> on State<W> {
  bool busy = false;
  String? error;

  Future<void> send(Future<void> Function() work) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await work();
    } catch (e) {
      final why = e is ApiError ? e.message : 'Something went wrong. Please try again.';
      // When its sheet was closed meanwhile, the message has to show by itself.
      mounted ? error = why : toast(why, kind: Tone.error);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
}

/// A text field with its name above it.
class Field extends StatelessWidget {
  const Field(
    this.label,
    this.value, {
    super.key,
    this.placeholder,
    this.note,
    this.lines = 1,
    this.max,
    this.enabled = true,
    this.focus = false,
    this.keyboard,
    this.onDone,
  });

  final String label;
  final TextEditingController value;
  final String? placeholder, note;
  final int lines;

  /// The most characters that the backend takes.
  final int? max;
  final bool enabled, focus;
  final TextInputType? keyboard;
  final VoidCallback? onDone;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ExcludeSemantics(
        child: Text(
          label,
          style: text(14, weight: FontWeight.w500, color: neutral400),
        ),
      ),
      const SizedBox(height: 4),
      Semantics(
        label: label,
        child: TextField(
          controller: value,
          enabled: enabled,
          autofocus: focus,
          minLines: lines,
          maxLines: lines,
          maxLength: max,
          keyboardType: keyboard ?? (lines > 1 ? TextInputType.multiline : TextInputType.text),
          textCapitalization: keyboard == null ? TextCapitalization.sentences : TextCapitalization.none,
          textInputAction: lines > 1 ? null : TextInputAction.done,
          onSubmitted: onDone == null ? null : (_) => onDone!(),
          style: text(14),
          decoration: InputDecoration(hintText: placeholder, counterText: ''),
        ),
      ),
      if (note != null)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(note!, style: text(12, color: neutral400)),
        ),
    ],
  );
}

/// A word to choose, among others.
class Choice extends StatelessWidget {
  const Choice(this.word, {super.key, required this.chosen, required this.onTap, this.colors});
  final String word;
  final bool chosen;
  final VoidCallback? onTap;

  /// Its own colours once it's chosen.
  final List<Color>? colors;

  @override
  Widget build(BuildContext context) => Tap(
    label: word,
    selected: chosen,
    onTap: onTap,
    child: Container(
      constraints: const BoxConstraints(minHeight: 40),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
      decoration: BoxDecoration(
        color: chosen ? brand500 : const Color(0x12ffffff),
        gradient: chosen && colors != null ? LinearGradient(colors: colors!) : null,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Center(
        widthFactor: 1,
        heightFactor: 1,
        child: Text(
          word,
          style: text(14, weight: FontWeight.w600, color: chosen && colors == null ? Colors.black : Colors.white),
        ),
      ),
    ),
  );
}

/// Something went wrong, isn't there or isn't yours to see.
class Problem extends StatelessWidget {
  const Problem({
    super.key,
    required this.title,
    this.message,
    this.icon = LucideIcons.circleAlert,
    this.color = danger400,
    this.onRetry,
    this.retry = 'Try Again',
    this.full = false,
  });

  final String title;
  final String? message;
  final IconData icon;
  final Color color;
  final VoidCallback? onRetry;
  final String retry;

  /// Fills a page rather than a row.
  final bool full;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(horizontal: 24, vertical: full ? 64 : 40),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .04),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: .2)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: full ? 64 : 48,
            height: full ? 64 : 48,
            margin: const EdgeInsets.only(bottom: 16),
            decoration: BoxDecoration(color: color.withValues(alpha: .1), borderRadius: BorderRadius.circular(16)),
            child: Icon(icon, size: full ? 32 : 24, color: color),
          ),
          Text(title, textAlign: TextAlign.center, style: display(full ? 20 : 16)),
          if (message != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                message!,
                textAlign: TextAlign.center,
                style: text(full ? 14 : 12, color: neutral400),
              ),
            ),
          if (onRetry != null)
            Padding(
              padding: const EdgeInsets.only(top: 20),
              child: Pill(
                retry,
                icon: LucideIcons.refreshCw,
                onTap: onRetry,
                size: full ? 14 : 12,
                fill: color.withValues(alpha: .15),
                color: Color.lerp(color, Colors.white, .3)!,
              ),
            ),
        ],
      ),
    ),
  );
}

/// A page about something that isn't there.
class Missing extends StatelessWidget {
  const Missing({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.color = neutral500,
    required this.actions,
  });
  final IconData icon;
  final String title, message;
  final Color color;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 72),
    child: Column(
      children: [
        Container(
          width: 80,
          height: 80,
          decoration: BoxDecoration(
            color: neutral900,
            shape: BoxShape.circle,
            border: Border.all(color: const Color(0x1affffff)),
          ),
          child: Icon(icon, size: 36, color: color),
        ),
        const SizedBox(height: 24),
        Semantics(
          header: true,
          child: Text(title, textAlign: TextAlign.center, style: display(24)),
        ),
        const SizedBox(height: 8),
        Text(
          message,
          textAlign: TextAlign.center,
          style: text(14, color: neutral400),
        ),
        const SizedBox(height: 28),
        Wrap(spacing: 12, runSpacing: 12, alignment: WrapAlignment.center, children: actions),
      ],
    ),
  );
}

/// Nothing here yet, and what to do about it.
class Blank extends StatelessWidget {
  const Blank(this.message, {super.key, this.title, this.icon, this.action});
  final String message;
  final String? title;
  final IconData? icon;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
    decoration: BoxDecoration(
      color: neutral900.withValues(alpha: .3),
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: neutral800),
    ),
    child: Column(
      children: [
        if (icon != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Icon(icon, size: 36, color: neutral600),
          ),
        if (title != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(title!, textAlign: TextAlign.center, style: display(18)),
          ),
        Text(
          message,
          textAlign: TextAlign.center,
          style: text(title == null ? 14 : 12, color: neutral400),
        ),
        if (action != null) Padding(padding: const EdgeInsets.only(top: 20), child: action),
      ],
    ),
  );
}
