import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'models.dart';
import 'theme.dart';

/// The colours around a cover, made from its own.
class Tint {
  const Tint(this.back, this.deep, this.accent);

  /// Only the hue is the cover's. How light each one is stays the same, so words are readable on all of them.
  factory Tint.of(Color color) {
    final HSLColor(:hue, :saturation) = HSLColor.fromColor(color);
    Color at(double least, double most, double light) =>
        HSLColor.fromAHSL(1, hue, saturation.clamp(least, most), light).toColor();
    return Tint(at(.35, .55, .16), at(.35, .5, .06), at(.65, .9, .75));
  }

  /// Behind the controls, at the bottom of the screen, and for what is active.
  final Color back, deep, accent;

  /// Musify's own, for a cover in black and white or none at all.
  static const plain = Tint(Color(0xff1a2c24), canvas, brand400);

  static Tint lerp(Tint a, Tint b, double t) =>
      Tint(Color.lerp(a.back, b.back, t)!, Color.lerp(a.deep, b.deep, t)!, Color.lerp(a.accent, b.accent, t)!);
}

/// The colour that catches the eye in a picture (RGBA, four bytes a pixel). Null when it's black and white.
Color? mainColor(Uint8List pixels) {
  // Twelve kinds of colour. The strongest wins, and strong pixels count for more.
  final sums = List.generate(12, (_) => [0.0, 0.0, 0.0, 0.0]);
  for (var i = 0; i + 3 < pixels.length; i += 4) {
    final color = Color.fromARGB(255, pixels[i], pixels[i + 1], pixels[i + 2]);
    final HSVColor(:hue, :saturation, :value) = HSVColor.fromColor(color);
    final weight = saturation * value * saturation * value;
    final sum = sums[((hue + 15) ~/ 30) % 12];
    for (final (j, part) in [1.0, color.r, color.g, color.b].indexed) {
      sum[j] += part * weight;
    }
  }
  final best = sums.reduce((a, b) => a[0] >= b[0] ? a : b);
  if (best[0] < pixels.length / 4 * .003) return null;
  return Color.from(alpha: 1, red: best[1] / best[0], green: best[2] / best[0], blue: best[3] / best[0]);
}

final _known = <String, Tint>{};

/// Builds with the colours of a cover, and fades when another one comes.
class Tinted extends StatefulWidget {
  const Tinted(this.artwork, {super.key, required this.builder});
  final String? artwork;
  final Widget Function(BuildContext context, Tint tint) builder;

  @override
  State<Tinted> createState() => _TintedState();
}

class _TintedState extends State<Tinted> {
  late Tint _tint = _known[widget.artwork] ?? Tint.plain;

  @override
  void initState() {
    super.initState();
    unawaited(_find());
  }

  @override
  void didUpdateWidget(Tinted old) {
    super.didUpdateWidget(old);
    if (old.artwork != widget.artwork) unawaited(_find());
  }

  Future<void> _find() async {
    final artwork = widget.artwork;
    final tint = _known[artwork] ?? await _read(artwork);
    // Without a connection the cover may still come.
    if (tint != null && artwork != null) _known[artwork] = tint;
    if (mounted && artwork == widget.artwork) setState(() => _tint = tint ?? Tint.plain);
  }

  static Future<Tint?> _read(String? artwork) async {
    // The size that small covers load anyway.
    final address = coverAddress(artwork, 150);
    if (address == null) return null;
    final from = downloads.cover(artwork) ?? address;
    final picture = from.isScheme('file') ? FileImage(File.fromUri(from)) : CachedNetworkImageProvider('$from');
    final stream = ResizeImage(picture as ImageProvider, width: 32, height: 32).resolve(ImageConfiguration.empty);
    final loaded = Completer<ui.Image?>();
    final listener = ImageStreamListener(
      (info, _) => loaded.isCompleted ? info.dispose() : loaded.complete(info.image),
      onError: (_, _) => loaded.isCompleted ? null : loaded.complete(null),
    );
    stream.addListener(listener);
    final image = await loaded.future;
    final pixels = await image?.toByteData();
    image?.dispose();
    stream.removeListener(listener);
    if (pixels == null) return null;
    final color = mainColor(pixels.buffer.asUint8List());
    return color == null ? Tint.plain : Tint.of(color);
  }

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder(
    tween: _Fade(end: _tint),
    duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 500),
    curve: Curves.easeOut,
    builder: (context, tint, _) => widget.builder(context, tint),
  );
}

class _Fade extends Tween<Tint> {
  _Fade({super.end});

  @override
  Tint lerp(double t) => Tint.lerp(begin!, end!, t);
}
