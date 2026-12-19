import 'dart:math' as math;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import 'app_theme.dart';
import 'design.dart';
import 'live_area_chart.dart' show chartTooltipDecoration;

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
    this.startSize,
  });

  /// In place of a chart's hover tooltip, at [tooltip] in the target's own
  /// coordinates ([global] on screen): it opens from the tooltip's corner
  /// on the side of the moment it was on, about as wide as [width], and
  /// unfolds from the tooltip's size without scaling, so the tooltip stays
  /// exactly where it was and becomes the details. It goes the other way
  /// where there is no room.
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
      startScale: 1,
      startOpacity: 1,
      startSize: global.size,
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

  /// Set when it takes a tooltip's place: it unfolds from this size at its
  /// [corner], and its content draws the tooltip's surface itself.
  final Size? startSize;

  /// The popover's corner that sits at [point].
  Alignment get corner => Alignment(left ? 1 : -1, up ? 1 : -1);
}

/// A card that floats above the page next to where the user clicked, and
/// moves with it when the page scrolls: details appear where the eye
/// already is, nothing on the page moves, and the page stays usable.
///
/// It grows out of the clicked point when [child] is set and shrinks back
/// when it is cleared. A click outside it, Escape or [onDismiss] close it.
/// With a mouse it can be dragged aside (by its handle on top or anywhere
/// on it), e.g. to see the chart beneath; it stays on screen, and the next
/// moment opens at its click again.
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

  /// How far the user dragged it from where it opened.
  Offset _dragged = Offset.zero;
  final _cardKey = GlobalKey();

  /// Where the card was and how far it had been dragged when the current
  /// drag started, and how far the pointer has moved since. Measured from
  /// the start, as several moves can come within one frame.
  Rect? _dragFrom;
  Offset _draggedBefore = Offset.zero;
  Offset _pointerMoved = Offset.zero;

  void _dragStart() {
    final box = _cardKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    _dragFrom = box.localToGlobal(Offset.zero) & box.size;
    _draggedBefore = _dragged;
    _pointerMoved = Offset.zero;
  }

  /// Moves it with the pointer, as far as it stays inside the window.
  void _drag(Offset delta) {
    final from = _dragFrom;
    if (from == null) return;
    _pointerMoved += delta;
    final screen = MediaQuery.sizeOf(context);
    const margin = 8.0;
    final dx = _pointerMoved.dx.clamp(
      math.min(0.0, margin - from.left),
      math.max(0.0, screen.width - margin - from.right),
    );
    final dy = _pointerMoved.dy.clamp(
      math.min(0.0, margin - from.top),
      math.max(0.0, screen.height - margin - from.bottom),
    );
    setState(
      () => _dragged = _draggedBefore + Offset(dx.toDouble(), dy.toDouble()),
    );
  }

  @override
  void initState() {
    super.initState();
    _sync();
    // Always shown (empty while closed), so a popover appears in the very
    // frame it is asked for: in a tooltip's place, the tooltip doesn't
    // vanish for a frame before the popover takes over.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _portal.show();
    });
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
      // A new moment opens at its click, not where the last one was dragged.
      if (moved || old?.popover == null || _closing) _dragged = Offset.zero;
      _shown = popover;
      _anchor = anchor;
      _closing = false;
      if (moved || old?.popover == null) _animation.forward(from: 0);
    } else if (_shown != null) {
      // A tooltip open in it goes first.
      if (!_closing) Tooltip.dismissAllToolTips();
      _closing = true;
      _animation.reverse().whenComplete(() {
        if (!mounted || widget.popover != null) return;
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
        offset: anchor.point + gap + _dragged,
        followerAnchor: anchor.corner,
        targetAnchor: Alignment.topLeft,
        showWhenUnlinked: false,
        // Tooltips in the card open in an overlay of its own: one in the
        // page's overlay would sit outside the follower, whose place is
        // only known once painted, and fails its layout (a red frame in
        // debug builds while pointing at a row).
        child: Overlay.wrap(
          clipBehavior: Clip.none,
          alwaysSizeToContent: true,
          child: TapRegion(
            onTapOutside: (_) => widget.onDismiss(),
            child: CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.escape):
                    widget.onDismiss,
              },
              child: Focus(
                autofocus: true,
                // While it goes away, nothing in it reacts to the mouse (a
                // tooltip would open in a card that is gone).
                child: IgnorePointer(
                  ignoring: _closing,
                  child: TooltipVisibility(
                    visible: !_closing,
                    child: FadeTransition(
                      opacity: Tween(
                        // Closing fades it out completely.
                        begin: _closing ? 0.0 : anchor.startOpacity,
                        end: 1.0,
                      ).animate(curve),
                      child: anchor.startSize != null
                          ? _unfolding(
                              shown,
                              anchor.startSize!,
                              anchor,
                              screen,
                              curve,
                            )
                          : reduceMotion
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
          ),
        ),
      ),
    );
  }

  /// In a tooltip's place: the tooltip's surface, unfolding from its size
  /// at the anchored corner, so what the tooltip showed doesn't move.
  Widget _unfolding(
    Widget child,
    Size start,
    PopoverAnchor anchor,
    Size screen,
    Animation<double> curve,
  ) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: screen.width - 16,
        maxHeight: math.max(200, math.min(anchor.room, screen.height * 0.85)),
      ),
      child: GestureDetector(
        supportedDevices: const {
          PointerDeviceKind.mouse,
          PointerDeviceKind.trackpad,
        },
        onPanStart: (_) => _dragStart(),
        onPanUpdate: (d) => _drag(d.delta),
        onPanEnd: (_) => _dragFrom = null,
        child: MouseRegion(
          key: const Key('popover-drag-handle'),
          cursor: SystemMouseCursors.move,
          child: AnimatedBuilder(
            animation: curve,
            builder: (context, child) => _Unfold(
              key: _cardKey,
              start: start,
              t: reduceMotion ? 1 : curve.value,
              corner: anchor.corner,
              decoration: chartTooltipDecoration(context),
              child: child!,
            ),
            child: Material(
              key: const Key('moment-popover'),
              type: MaterialType.transparency,
              child: SingleChildScrollView(child: child),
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
        key: _cardKey,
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
          // Dragged with a mouse only: on touch screens a swipe scrolls it.
          child: GestureDetector(
            supportedDevices: const {
              PointerDeviceKind.mouse,
              PointerDeviceKind.trackpad,
            },
            onPanStart: (_) => _dragStart(),
            onPanUpdate: (d) => _drag(d.delta),
            onPanEnd: (_) => _dragFrom = null,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _DragHandle(),
                Flexible(child: SingleChildScrollView(child: child)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Shows [child] on [decoration] from [start] size at [corner] to all of
/// it as [t] goes from 0 to 1. Only what is painted grows: the layout stays
/// at its full size, so nothing in it moves or lays out again meanwhile.
class _Unfold extends SingleChildRenderObjectWidget {
  const _Unfold({
    super.key,
    required this.start,
    required this.t,
    required this.corner,
    required this.decoration,
    required super.child,
  });

  final Size start;
  final double t;
  final Alignment corner;
  final BoxDecoration decoration;

  @override
  _RenderUnfold createRenderObject(BuildContext context) =>
      _RenderUnfold(start, t, corner, decoration);

  @override
  void updateRenderObject(BuildContext context, _RenderUnfold box) => box
    ..start = start
    ..t = t
    ..corner = corner
    ..decoration = decoration;
}

class _RenderUnfold extends RenderProxyBox {
  _RenderUnfold(this._start, this._t, this._corner, this._decoration);

  Size _start;
  set start(Size v) {
    if (v == _start) return;
    _start = v;
    markNeedsPaint();
  }

  double _t;
  set t(double v) {
    if (v == _t) return;
    _t = v;
    markNeedsPaint();
  }

  Alignment _corner;
  set corner(Alignment v) {
    if (v == _corner) return;
    _corner = v;
    markNeedsPaint();
  }

  BoxDecoration _decoration;
  BoxPainter? _painter;
  set decoration(BoxDecoration v) {
    if (v == _decoration) return;
    _decoration = v;
    _painter?.dispose();
    _painter = null;
    markNeedsPaint();
  }

  /// The part shown, at the [_corner].
  Rect get _shown {
    double grow(double from, double to) =>
        from >= to ? to : from + (to - from) * _t;
    final shown = Size(
      grow(_start.width, size.width),
      grow(_start.height, size.height),
    );
    return _corner.inscribe(shown, Offset.zero & size);
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) =>
      _shown.contains(position) && super.hitTest(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) {
    final shown = _shown.shift(offset);
    (_painter ??= _decoration.createBoxPainter(markNeedsPaint)).paint(
      context.canvas,
      shown.topLeft,
      ImageConfiguration(size: shown.size),
    );
    final radius = _decoration.borderRadius?.resolve(TextDirection.ltr);
    layer = context.pushClipRRect(
      needsCompositing,
      offset,
      shown.shift(-offset),
      (radius ?? BorderRadius.zero).toRRect(shown.shift(-offset)),
      (context, offset) => super.paint(context, offset),
      oldLayer: layer as ClipRRectLayer?,
    );
  }

  @override
  void dispose() {
    _painter?.dispose();
    super.dispose();
  }
}

/// The grip on top of a [MomentPopover]: shows that it can be moved.
class _DragHandle extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Tooltip(
      message: l10n.popoverDragHint,
      waitDuration: const Duration(milliseconds: 600),
      child: MouseRegion(
        key: const Key('popover-drag-handle'),
        cursor: SystemMouseCursors.move,
        child: SizedBox(
          height: 14,
          child: Center(
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: AppTokens.of(context).border,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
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
/// just stays. The ring is painted around [child] in the controls' shape, so
/// nothing moves.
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
    // The shape of the controls, so the ring hugs the button.
    final radius = BorderRadius.circular(Radii.md);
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
            shape: RoundedRectangleBorder(borderRadius: radius),
            shadows: [
              BoxShadow(
                color: accent.withValues(alpha: 0.5 * wave),
                blurRadius: 2 + 6 * wave,
                spreadRadius: 3 * wave,
              ),
            ],
          ),
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: ShapeDecoration(
              shape: RoundedRectangleBorder(
                borderRadius: radius,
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
