import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../theme.dart';

/// Follows a finger sideways, and does something when it was pulled far enough. Buttons do the same things elsewhere:
/// not everyone can swipe.
class Swipe extends StatefulWidget {
  const Swipe({super.key, this.onLeft, this.onRight, this.behind, this.before, this.after, required this.child});
  final VoidCallback? onLeft, onRight;

  /// What lies to the left and right of [child], for one that has a size of its own. Each needs a key: when the child
  /// becomes one of them, however that came, they move over together.
  final Widget? before, after;

  /// Comes out from under [child], which then only moves a little. Without it, the next child comes in from the side.
  final Widget? behind;
  final Widget child;

  @override
  State<Swipe> createState() => _SwipeState();
}

class _SwipeState extends State<Swipe> {
  double _moved = 0;
  bool _held = false, _allowed = false;

  /// How far it was pulled when you let go, until the next frame.
  double _left = 0;

  static const _enough = 72.0;
  VoidCallback? _action(double way) => way > 0 ? widget.onRight : widget.onLeft;

  void _start(DragDownDetails touch) {
    // Android's own back gesture starts at the edges.
    final edge = MediaQuery.systemGestureInsetsOf(context), x = touch.globalPosition.dx;
    _allowed = x >= edge.left && x <= MediaQuery.sizeOf(context).width - edge.right;
  }

  void _move(DragUpdateDetails drag) {
    final to = _moved + drag.delta.dx;
    if (!_allowed || _action(to) == null && to != 0) return;
    if (_moved.abs() < _enough && to.abs() >= _enough) buzz();
    setState(() {
      _held = true;
      _moved = widget.behind == null ? to : to.clamp(-_enough * 1.4, _enough * 1.4);
    });
  }

  void _end(double speed) {
    final way = _moved, flung = speed.abs() > 700 && speed.sign == way.sign && way.abs() > 24;
    final done = way.abs() >= _enough || flung;
    setState(() {
      _held = false;
      _moved = 0;
      _left = way;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _left = 0);
    if (!done) return;
    _action(way)!();
    if (widget.behind != null || widget.before != null || widget.after != null) return;
    setState(() => _comeFrom(-way.sign));
  }

  /// In from the right (1) or the left (-1), and then into its place.
  void _comeFrom(double side) {
    if (MediaQuery.disableAnimationsOf(context)) return;
    _held = true;
    _moved = _left + side * MediaQuery.sizeOf(context).width;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() {
        _held = false;
        _moved = 0;
      });
    });
  }

  @override
  void didUpdateWidget(Swipe old) {
    super.didUpdateWidget(old);
    final now = widget.child.key;
    if (now == null || now == old.child.key) return;
    if (now == old.after?.key) _comeFrom(1);
    if (now == old.before?.key) _comeFrom(-1);
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    onHorizontalDragDown: _start,
    onHorizontalDragUpdate: _move,
    onHorizontalDragEnd: (drag) => _end(drag.primaryVelocity ?? 0),
    onHorizontalDragCancel: () => _end(0),
    excludeFromSemantics: true,
    child: Stack(
      children: [
        if (widget.behind != null && _moved != 0) Positioned.fill(child: widget.behind!),
        AnimatedContainer(
          duration: _held ? Duration.zero : const Duration(milliseconds: 200),
          curve: Curves.easeOut,
          transform: Matrix4.translationValues(_moved, 0, 0),
          color: widget.behind != null && _moved != 0 ? canvas : null,
          child: widget.before == null && widget.after == null
              ? widget.child
              : Stack(
                  clipBehavior: Clip.none,
                  children: [
                    for (final (place, page) in [(-1.0, widget.before), (0.0, widget.child), (1.0, widget.after)])
                      if (page != null)
                        Positioned.fill(
                          key: page.key,
                          child: FractionalTranslation(translation: Offset(place, 0), child: page),
                        ),
                  ],
                ),
        ),
      ],
    ),
  );
}
