import 'package:flutter/material.dart';

import '../ui/ui.dart';

/// Skeleton block color on white, and the sheen that sweeps across it.
const _block = Color(0xFFEDEFF3);
const _sheen = Color(0xFFF8F9FB);

/// Sweeps a soft highlight from left to right across the opaque parts of
/// [child], the usual loading sheen. Holds still when the system asks for
/// reduced motion.
class SkeletonShimmer extends StatefulWidget {
  const SkeletonShimmer(
      {super.key,
      required this.child,
      this.base = _block,
      this.highlight = _sheen});
  final Widget child;
  final Color base, highlight;

  @override
  State<SkeletonShimmer> createState() => _SkeletonShimmerState();
}

class _SkeletonShimmerState extends State<SkeletonShimmer>
    with SingleTickerProviderStateMixin {
  late final _sweep = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1400));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _sweep
        ..stop()
        ..value = 0;
    } else if (!_sweep.isAnimating) {
      // Start from a shared clock, so every skeleton on screen sweeps in step.
      _sweep
        ..value = DateTime.now().millisecondsSinceEpoch % 1400 / 1400
        ..repeat();
    }
  }

  @override
  void dispose() {
    _sweep.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _sweep,
        child: widget.child,
        builder: (context, child) => ShaderMask(
          blendMode: BlendMode.srcATop,
          shaderCallback: (rect) => LinearGradient(
            colors: [widget.base, widget.highlight, widget.base],
            stops: const [.35, .5, .65],
            transform: _Slide(_sweep.value),
          ).createShader(rect),
          child: child,
        ),
      );
}

/// Moves a gradient from fully left of its box to fully right of it.
class _Slide extends GradientTransform {
  const _Slide(this.progress);
  final double progress;

  @override
  Matrix4 transform(Rect bounds, {TextDirection? textDirection}) =>
      Matrix4.translationValues(bounds.width * (progress * 2 - 1), 0, 0);
}

Widget _bar({double? width, required double height, double radius = 6}) =>
    Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
            color: _block, borderRadius: BorderRadius.circular(radius)));

/// Fills the preview until the live preview shows: white like the preview
/// itself, with a faint sheen sweeping across it.
class EasyPreviewSkeleton extends StatelessWidget {
  const EasyPreviewSkeleton({super.key});

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'Loading preview',
        child: const SkeletonShimmer(
          base: AppColors.paper,
          highlight: Color(0xFFF1F2F6),
          child: ColoredBox(color: AppColors.paper, child: SizedBox.expand()),
        ),
      );
}

/// The thumbnail row under the preview, while the views load.
class EasyThumbnailsSkeleton extends StatelessWidget {
  const EasyThumbnailsSkeleton({super.key, this.count = 4});
  final int count;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: SkeletonShimmer(
          child: Padding(
            // Same insets and sizes as the real thumbnail row.
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Row(children: [
              for (var i = 0; i < count; i++) ...[
                if (i > 0) const SizedBox(width: 10),
                _bar(width: 64, height: 64, radius: 12),
              ],
            ]),
          ),
        ),
      );
}

/// Stands in for [EasyCustomizationPanel] while the design loads: the same
/// heading, section label and field cards, as blocks with a sweeping sheen.
class EasyCustomizationSkeleton extends StatelessWidget {
  const EasyCustomizationSkeleton({super.key});

  static Widget _card() => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.line)),
        child: SkeletonShimmer(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _bar(width: 96, height: 14),
            const SizedBox(height: 14),
            Row(children: [
              _bar(width: 56, height: 56, radius: 10),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _bar(width: double.infinity, height: 12),
                      const SizedBox(height: 8),
                      _bar(width: 120, height: 12),
                    ]),
              ),
            ]),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Loading personalization options',
      child: ExcludeSemantics(
        child: Padding(
          // Same insets as EasyCustomizationPanel, so nothing jumps when the
          // real form replaces this.
          padding: const EdgeInsets.fromLTRB(16, 22, 16, 8),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SkeletonShimmer(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: _bar(width: 140, height: 24, radius: 8),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 22, 16, 10),
                      child: _bar(width: 80, height: 11, radius: 4),
                    ),
                  ]),
            ),
            _card(),
            const SizedBox(height: 10),
            _card(),
          ]),
        ),
      ),
    );
  }
}
