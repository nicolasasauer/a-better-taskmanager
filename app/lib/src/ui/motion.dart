import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app_theme.dart';

/// Where a popover opens: beside a point of the widget behind [link], to
/// the left or right of it and up or down, so it stays on screen.
@immutable
class PopoverAnchor {
  const PopoverAnchor({
    required this.link,
    required this.point,
    this.left = false,
    this.up = false,
    this.room = double.infinity,
  });

  /// The point from [pointer], opening away from the nearer screen edges.
  factory PopoverAnchor.at(LayerLink link, PointerEvent pointer, Size screen) {
    final up = pointer.position.dy > screen.height * 0.55;
    return PopoverAnchor(
      link: link,
      point: pointer.localPosition,
      left: pointer.position.dx > screen.width / 2,
      up: up,
      room: up
          ? pointer.position.dy - 24
          : screen.height - pointer.position.dy - 24,
    );
  }

  final LayerLink link;

  /// The point in the target's own coordinates.
  final Offset point;
  final bool left;
  final bool up;

  /// The height there is towards the window's edge on the open side: the
  /// popover is no taller, and scrolls inside.
  final double room;

  /// The popover's corner that sits at [point].
  Alignment get corner => Alignment(left ? 1 : -1, up ? 1 : -1);
}

/// A card that floats above the page next to where the user clicked, and
/// moves with it when the page scrolls: details appear where the eye
/// already is, nothing on the page moves, and the page stays usable.
///
/// It grows out of the clicked point when [child] is set and shrinks back
/// when it is cleared. A click outside it, Escape or [onDismiss] close it.
class MomentPopover extends StatefulWidget {
  const MomentPopover({
    super.key,
    required this.anchor,
    required this.popover,
    required this.onDismiss,
    required this.child,
    this.width = 600,
  });

  /// Where it opens; `null` while closed.
  final PopoverAnchor? anchor;

  /// What it shows; `null` closes it.
  final Widget? popover;

  final VoidCallback onDismiss;

  /// The page it floats over.
  final Widget child;
  final double width;

  @override
  State<MomentPopover> createState() => _MomentPopoverState();
}

class _MomentPopoverState extends State<MomentPopover>
    with SingleTickerProviderStateMixin {
  final _portal = OverlayPortalController();
  late final _animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
    reverseDuration: const Duration(milliseconds: 120),
  );

  /// What is shown, kept while it shrinks away.
  Widget? _shown;
  PopoverAnchor? _anchor;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(MomentPopover old) {
    super.didUpdateWidget(old);
    _sync(old);
  }

  void _sync([MomentPopover? old]) {
    final popover = widget.popover;
    final anchor = widget.anchor;
    if (popover != null && anchor != null) {
      final moved =
          old?.anchor?.link != anchor.link ||
          old?.anchor?.point != anchor.point;
      _shown = popover;
      _anchor = anchor;
      if (!_portal.isShowing) {
        // Not inside build: the portal shows from the next frame.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && widget.popover != null) _portal.show();
        });
      }
      if (moved || old?.popover == null) _animation.forward(from: 0);
    } else if (_shown != null) {
      _animation.reverse().whenComplete(() {
        if (!mounted || widget.popover != null) return;
        _portal.hide();
        setState(() => _shown = null);
      });
    }
  }

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => OverlayPortal(
    controller: _portal,
    overlayChildBuilder: _overlay,
    child: widget.child,
  );

  Widget _overlay(BuildContext context) {
    final anchor = _anchor;
    final shown = _shown;
    if (anchor == null || shown == null) return const SizedBox.shrink();
    final screen = MediaQuery.sizeOf(context);
    final width = math.min(widget.width, screen.width - 32);
    final curve = CurvedAnimation(
      parent: _animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    // A small gap between the click and the card, on its open side.
    final gap = Offset(anchor.left ? -12 : 12, anchor.up ? -12 : 12);
    return Positioned(
      left: 0,
      top: 0,
      child: CompositedTransformFollower(
        link: anchor.link,
        offset: anchor.point + gap,
        followerAnchor: anchor.corner,
        targetAnchor: Alignment.topLeft,
        showWhenUnlinked: false,
        child: TapRegion(
          onTapOutside: (_) => widget.onDismiss(),
          child: CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.escape):
                  widget.onDismiss,
            },
            child: Focus(
              autofocus: true,
              child: FadeTransition(
                opacity: curve,
                child: reduceMotion
                    ? _card(shown, width, screen, anchor.room)
                    : ScaleTransition(
                        alignment: anchor.corner,
                        scale: Tween(begin: 0.9, end: 1.0).animate(curve),
                        child: _card(shown, width, screen, anchor.room),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _card(Widget child, double width, Size screen, double room) {
    final tokens = AppTokens.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final radius = BorderRadius.circular(12);
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: width,
        minWidth: width,
        // Up to the window's edge, and never taller than most of the
        // window; it scrolls inside instead.
        maxHeight: math.max(200, math.min(room, screen.height * 0.75)),
      ),
      // A soft shadow and a fine edge: it floats, without a heavy frame.
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          border: Border.all(color: tokens.border),
          boxShadow: [
            BoxShadow(
              blurRadius: 28,
              offset: const Offset(0, 10),
              color: Colors.black.withValues(alpha: dark ? 0.5 : 0.16),
            ),
          ],
        ),
        child: Material(
          key: const Key('moment-popover'),
          borderRadius: radius,
          clipBehavior: Clip.antiAlias,
          color: tokens.panel,
          child: SingleChildScrollView(child: child),
        ),
      ),
    );
  }
}

/// Grows [child] open from the top and fades it in the first time it is
/// built, then keeps it in view: for details that open inside a page.
class AppearIn extends StatefulWidget {
  const AppearIn({super.key, required this.child});

  final Widget child;

  @override
  State<AppearIn> createState() => _AppearInState();
}

class _AppearInState extends State<AppearIn>
    with SingleTickerProviderStateMixin {
  late final _animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  );

  @override
  void initState() {
    super.initState();
    // Once it has its full size, scroll so all of it shows.
    _animation.forward().whenComplete(() {
      if (!mounted) return;
      Scrollable.ensureVisible(
        context,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
    });
  }

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final curve = CurvedAnimation(
      parent: _animation,
      curve: Curves.easeOutCubic,
    );
    return SizeTransition(
      sizeFactor: curve,
      alignment: Alignment.topCenter,
      child: FadeTransition(opacity: curve, child: widget.child),
    );
  }
}

/// Fades [child] in and lets it settle into place from slightly below the
/// first time it is built: give it a new key when the content it shows
/// changes (another folder, another tab), so the change is seen instead of
/// swapped silently. Only a fade with "reduce motion".
class FadeIn extends StatefulWidget {
  const FadeIn({super.key, required this.child});

  final Widget child;

  @override
  State<FadeIn> createState() => _FadeInState();
}

class _FadeInState extends State<FadeIn> with SingleTickerProviderStateMixin {
  late final _animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
  )..forward();

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final curve = CurvedAnimation(
      parent: _animation,
      curve: Curves.easeOutCubic,
    );
    final faded = FadeTransition(opacity: curve, child: widget.child);
    if (MediaQuery.disableAnimationsOf(context)) return faded;
    return SlideTransition(
      position: Tween(
        begin: const Offset(0, 0.02),
        end: Offset.zero,
      ).animate(curve),
      child: faded,
    );
  }
}

/// Scrolls the enclosing scroll view so the widget of [key] comes into view
/// once it has been laid out, but only if most of it is hidden below or
/// above: content that is already visible stays put. Its top lands near
/// the top of the view, so a long result is read from its start.
void revealWhenBuilt(GlobalKey key, {Duration delay = Duration.zero}) {
  Future<void>.delayed(delay, () {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final context = key.currentContext;
      if (context == null || !context.mounted) return;
      final box = context.findRenderObject();
      final scrollable = Scrollable.maybeOf(context);
      if (box is! RenderBox || !box.hasSize || scrollable == null) return;
      final viewport = scrollable.context.findRenderObject();
      if (viewport is! RenderBox) return;
      final top = box.localToGlobal(Offset.zero, ancestor: viewport).dy;
      final height = viewport.size.height;
      // Enough of its start is visible: leave the page where it is.
      if (top >= 0 && top < height - math.min(160, box.size.height)) return;
      Scrollable.ensureVisible(
        context,
        alignment: 0.1,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
      );
    });
  });
}
