import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app_theme.dart';
import 'design.dart';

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
    this.gap = 12,
    this.startScale = 0.9,
    this.startOpacity = 0,
  });

  /// In place of a chart's hover tooltip, at [tooltip] in the target's own
  /// coordinates ([global] on screen): it opens from the tooltip's corner
  /// on the side of the moment it was on, as wide as [width], and grows out
  /// of the tooltip's size, so the tooltip seems to stay where it was and
  /// become the details. It goes the other way where there is no room.
  factory PopoverAnchor.inPlaceOf(
    LayerLink link, {
    required Rect tooltip,
    required Rect global,
    required bool leftOfMoment,
    required Size screen,
    required double width,
  }) {
    final roomLeft = global.right - width >= 16;
    final roomRight = global.left + width <= screen.width - 16;
    final left = leftOfMoment ? roomLeft || !roomRight : !roomRight && roomLeft;
    final up = global.top > screen.height * 0.55;
    return PopoverAnchor(
      link: link,
      point: Offset(
        left ? tooltip.right : tooltip.left,
        up ? tooltip.bottom : tooltip.top,
      ),
      left: left,
      up: up,
      room: up ? global.bottom - 24 : screen.height - global.top - 24,
      gap: 0,
      startScale: (global.width / width).clamp(0.3, 0.95),
      startOpacity: 0.6,
    );
  }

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

  /// The space between [point] and the popover.
  final double gap;

  /// How large it starts when it opens, and how opaque.
  final double startScale;
  final double startOpacity;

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
    duration: Motion.fast,
    reverseDuration: Motion.fast,
  );

  /// What is shown, kept while it shrinks away.
  Widget? _shown;
  PopoverAnchor? _anchor;

  /// It is shrinking away.
  bool _closing = false;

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
      _closing = false;
      if (!_portal.isShowing) {
        // Not inside build: the portal shows from the next frame.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && widget.popover != null) _portal.show();
        });
      }
      if (moved || old?.popover == null) _animation.forward(from: 0);
    } else if (_shown != null) {
      _closing = true;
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
    final gap = Offset(
      anchor.left ? -anchor.gap : anchor.gap,
      anchor.up ? -anchor.gap : anchor.gap,
    );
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
                opacity: Tween(
                  // Closing fades it out completely.
                  begin: _closing ? 0.0 : anchor.startOpacity,
                  end: 1.0,
                ).animate(curve),
                child: reduceMotion
                    ? _card(shown, width, screen, anchor.room)
                    : ScaleTransition(
                        alignment: anchor.corner,
                        scale: Tween(
                          begin: anchor.startScale,
                          end: 1.0,
                        ).animate(curve),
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
    final radius = Radii.large;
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
          boxShadow: Elevation.floating(
            dark ? Brightness.dark : Brightness.light,
          ),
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
    duration: Motion.normal,
  );

  @override
  void initState() {
    super.initState();
    // Once it has its full size, scroll so all of it shows.
    _animation.forward().whenComplete(() {
      if (!mounted) return;
      Scrollable.ensureVisible(
        context,
        duration: Motion.of(context, Motion.slow),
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
    duration: Motion.normal,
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
        duration: Motion.of(context, Motion.slow),
        curve: Curves.easeOutCubic,
      );
    });
  });
}

/// Draws attention to [child] (the button that goes back to live) while
/// [active]: a soft ring in the accent colour pulses out of it a few times,
/// then stops – a reminder, not a distraction. It pulses again when
/// [active] turns on or [restart] changes. With "reduce motion" the ring
/// just stays. The ring is painted around [child], so nothing moves.
class PauseReminder extends StatefulWidget {
  const PauseReminder({
    super.key,
    required this.active,
    this.restart = 0,
    required this.child,
  });

  /// How often the ring pulses each time.
  static const pulses = 4;

  /// One pulse: out and back.
  static const period = Duration(milliseconds: 1400);

  final bool active;
  final int restart;
  final Widget child;

  @override
  State<PauseReminder> createState() => _PauseReminderState();
}

class _PauseReminderState extends State<PauseReminder>
    with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(
    vsync: this,
    duration: PauseReminder.period * PauseReminder.pulses,
  );

  @override
  void initState() {
    super.initState();
    if (widget.active) _pulse.forward();
  }

  @override
  void didUpdateWidget(PauseReminder old) {
    super.didUpdateWidget(old);
    if (!widget.active) {
      _pulse.reset();
    } else if (!old.active || old.restart != widget.restart) {
      _pulse.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.active) return widget.child;
    final accent = Theme.of(context).colorScheme.primary;
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return AnimatedBuilder(
      animation: _pulse,
      child: widget.child,
      builder: (context, child) {
        // 0 → 1 → 0 per pulse; after the last one, a faint ring stays.
        final phase = (_pulse.value * PauseReminder.pulses) % 1;
        final wave = _pulse.isAnimating && !still
            ? Curves.easeInOut.transform(1 - (2 * phase - 1).abs())
            : 0.0;
        // The glow behind the button, the ring on top of its edge.
        return DecoratedBox(
          key: const Key('pause-reminder'),
          decoration: ShapeDecoration(
            shape: const StadiumBorder(),
            shadows: [
              BoxShadow(
                color: accent.withValues(alpha: 0.5 * wave),
                blurRadius: 4 + 10 * wave,
                spreadRadius: 1 + 4 * wave,
              ),
            ],
          ),
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: ShapeDecoration(
              shape: StadiumBorder(
                side: BorderSide(
                  color: accent.withValues(alpha: 0.35 + 0.4 * wave),
                  width: 2,
                  strokeAlign: BorderSide.strokeAlignOutside,
                ),
              ),
            ),
            child: child,
          ),
        );
      },
    );
  }
}
