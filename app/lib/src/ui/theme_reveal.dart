import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// How long the switch between light and dark takes.
const themeRevealDuration = Duration(milliseconds: 550);

/// Switches between light and dark with a circle that grows from the
/// toggle and reveals the new look, instead of a hard cut. Without
/// animations (an accessibility setting) the switch is immediate.
///
/// Call [ThemeRevealState.capture] right before changing the theme.
class ThemeReveal extends StatefulWidget {
  const ThemeReveal({super.key, required this.child});

  final Widget child;

  @override
  State<ThemeReveal> createState() => ThemeRevealState();
}

class ThemeRevealState extends State<ThemeReveal>
    with SingleTickerProviderStateMixin {
  final _boundary = GlobalKey();
  late final _controller = AnimationController(
    vsync: this,
    duration: themeRevealDuration,
  )..addStatusListener(_onStatus);
  late final _radius = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeInOutCubic,
  );
  ui.Image? _snapshot;
  Offset _origin = Offset.zero;

  /// Freezes the current look and reveals the next one from [origin]
  /// (global position). Returns whether it will animate.
  bool capture(Offset origin) {
    final features =
        WidgetsBinding.instance.platformDispatcher.accessibilityFeatures;
    if (features.disableAnimations) return false;
    final boundary =
        _boundary.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null || !boundary.hasSize || boundary.debugNeedsPaint) {
      return false;
    }
    final image = boundary.toImageSync(
      pixelRatio: View.of(context).devicePixelRatio,
    );
    _snapshot?.dispose();
    setState(() {
      _snapshot = image;
      _origin = boundary.globalToLocal(origin);
    });
    _controller.forward(from: 0);
    return true;
  }

  void _onStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    _snapshot?.dispose();
    setState(() => _snapshot = null);
  }

  @override
  void dispose() {
    _controller.dispose();
    _snapshot?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = _snapshot;
    return Stack(
      textDirection: TextDirection.ltr,
      fit: StackFit.passthrough,
      children: [
        RepaintBoundary(key: _boundary, child: widget.child),
        if (snapshot != null)
          Positioned.fill(
            key: const Key('theme-reveal'),
            child: IgnorePointer(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final size = constraints.biggest;
                  // To the farthest corner, so the circle covers it all.
                  final maxRadius = [
                    Offset.zero,
                    Offset(size.width, 0),
                    Offset(0, size.height),
                    Offset(size.width, size.height),
                  ].map((c) => (c - _origin).distance).reduce(math.max);
                  return AnimatedBuilder(
                    animation: _radius,
                    builder: (context, child) => ClipPath(
                      clipper: _OutsideCircle(
                        _origin,
                        _radius.value * maxRadius,
                      ),
                      child: child,
                    ),
                    child: RawImage(image: snapshot, fit: BoxFit.fill),
                  );
                },
              ),
            ),
          ),
      ],
    );
  }
}

/// Everything except a circle: the old look shrinks away from it.
class _OutsideCircle extends CustomClipper<Path> {
  _OutsideCircle(this.center, this.radius);

  final Offset center;
  final double radius;

  @override
  Path getClip(Size size) => Path()
    ..fillType = PathFillType.evenOdd
    ..addRect(Offset.zero & size)
    ..addOval(Rect.fromCircle(center: center, radius: radius));

  @override
  bool shouldReclip(_OutsideCircle old) =>
      old.center != center || old.radius != radius;
}
