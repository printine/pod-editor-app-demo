import 'package:flutter/material.dart';

/// One embedded renderer, with horizontal browsing owned by Flutter. Vertical
/// gestures remain available to the surrounding product page.
class EasyPreviewSwipe extends StatefulWidget {
  const EasyPreviewSwipe({
    super.key,
    required this.index,
    required this.count,
    required this.onChanged,
    required this.child,
  });

  final int index, count;
  final ValueChanged<int>? onChanged;
  final Widget child;

  @override
  State<EasyPreviewSwipe> createState() => _EasyPreviewSwipeState();
}

class _EasyPreviewSwipeState extends State<EasyPreviewSwipe> {
  double _distance = 0;

  void _move(int delta) {
    final next = widget.index + delta;
    if (next >= 0 && next < widget.count) widget.onChanged?.call(next);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.count > 1 && widget.onChanged != null;
    return Semantics(
      onIncrease:
          enabled && widget.index < widget.count - 1 ? () => _move(1) : null,
      onDecrease: enabled && widget.index > 0 ? () => _move(-1) : null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragStart: enabled ? (_) => _distance = 0 : null,
        onHorizontalDragUpdate: enabled
            ? (details) => _distance += details.primaryDelta ?? 0
            : null,
        onHorizontalDragEnd: enabled
            ? (details) {
                final velocity = details.primaryVelocity ?? 0;
                if (velocity.abs() >= 350) {
                  _move(velocity < 0 ? 1 : -1);
                } else if (_distance.abs() >= 32) {
                  _move(_distance < 0 ? 1 : -1);
                }
              }
            : null,
        child: IgnorePointer(child: widget.child),
      ),
    );
  }
}
