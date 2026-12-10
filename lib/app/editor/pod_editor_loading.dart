import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// The SDK's 180px illustrations and 0.8s steps, used before WebView can paint.
class PodEditorLoading extends StatefulWidget {
  const PodEditorLoading({super.key, required this.startedAt});
  final int startedAt;
  @override
  State<PodEditorLoading> createState() => _PodEditorLoadingState();
}

class _PodEditorLoadingState extends State<PodEditorLoading>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 2400));
  late final _images = List.generate(
      3,
      (index) => SvgPicture.asset('assets/pod/editor-loading-$index.svg',
          width: 180, height: 180, excludeFromSemantics: true));

  void _syncAnimation() {
    _controller.stop();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 0;
    } else {
      _controller.value =
          ((DateTime.now().millisecondsSinceEpoch - widget.startedAt)
                      .clamp(0, 1 << 53) %
                  2400) /
              2400;
      if (TickerMode.of(context)) _controller.repeat();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimation();
  }

  @override
  void didUpdateWidget(covariant PodEditorLoading oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.startedAt != widget.startedAt) _syncAnimation();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
      color: Colors.white,
      child: Center(
          child: AnimatedBuilder(
              animation: _controller,
              builder: (_, __) {
                final milliseconds = _controller.value * 2400;
                final active = (milliseconds / 800).floor().clamp(0, 2);
                final opacity =
                    ((800 - milliseconds % 800) / 80).clamp(0.0, 1.0);
                return Column(mainAxisSize: MainAxisSize.min, children: [
                  SizedBox(
                      width: 180,
                      height: 180,
                      child: Stack(children: [
                        for (var index = 0; index < 3; index++)
                          Opacity(
                              key: ValueKey('editor-loading-image-$index'),
                              opacity: index == active ? opacity : 0,
                              child: _images[index]),
                      ])),
                  Text('Loading...',
                      style: const TextStyle(
                          fontFamily: 'Arial',
                          fontSize: 14,
                          height: 20 / 14,
                          color: Color(0xFF1C1C1E))),
                ]);
              })));
}
