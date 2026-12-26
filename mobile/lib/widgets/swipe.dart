import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../theme.dart';

/// Follows a finger sideways, and does something when it was pulled far enough. Buttons do the same things elsewhere:
/// not everyone can swipe.
class Swipe extends StatefulWidget {
  const Swipe({super.key, this.onLeft, this.onRight, this.behind, required this.child});
  final VoidCallback? onLeft, onRight;

  /// Comes out from under [child], which then only moves a little. Without it, the next child comes in from the side.
  final Widget? behind;
  final Widget child;

  @override
  State<Swipe> createState() => _SwipeState();
}

class _SwipeState extends State<Swipe> {
  double _moved = 0;
  bool _held = false, _allowed = false;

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
    });
    if (!done) return;
    _action(way)!();
    if (widget.behind != null || MediaQuery.disableAnimationsOf(context)) return;
    // From the other side, then into its place.
    setState(() {
      _held = true;
      _moved = -way.sign * context.size!.width;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() {
        _held = false;
        _moved = 0;
      });
    });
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
          child: widget.child,
        ),
      ],
    ),
  );
}
