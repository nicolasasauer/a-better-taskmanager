import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../model/devices.dart';
import '../model/monitor_controller.dart';
import '../model/window_mode.dart' show miniWindowSize;
import '../util/format.dart';
import 'app_theme.dart';
import 'chart_colors.dart';
import 'dashboard_page.dart' show OverviewChart;
import 'design.dart';
import 'live_area_chart.dart' show niceBytesCeiling, visibleRange;

/// How far back the network bar looks for its scale.
const _networkScaleSpan = Duration(seconds: 60);

/// The corner button, which the title row leaves room for.
const _buttonSize = 26.0;

/// The mini view: the whole (small, frameless, always on top) window shows
/// CPU, memory, GPU and network as short bars with their values.
///
/// Dragging it anywhere moves the window; a double-click, the button in its
/// corner, Escape or Enter bring the full view back.
class MiniOverview extends StatefulWidget {
  const MiniOverview({
    super.key,
    required this.controller,
    required this.onExit,
    required this.onDrag,
    required this.onOpen,
  });

  final MonitorController controller;
  final VoidCallback onExit;
  final VoidCallback onDrag;

  /// Brings the full view back, showing [chart] on the overview.
  final ValueChanged<OverviewChart> onOpen;

  @override
  State<MiniOverview> createState() => _MiniOverviewState();
}

class _MiniOverviewState extends State<MiniOverview> {
  final _focus = FocusNode(debugLabel: 'mini-view');

  @override
  void initState() {
    super.initState();
    // Escape and Enter work right away, without a click first.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyDownEvent &&
        (event.logicalKey == LogicalKeyboardKey.escape ||
            event.logicalKey == LogicalKeyboardKey.enter)) {
      widget.onExit();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    // While the window changes size, it is briefly smaller than the mini
    // view: then the view keeps its size and is cut off, rather than
    // squeezed.
    return LayoutBuilder(
      builder: (context, constraints) => ClipRect(
        child: OverflowBox(
          alignment: AlignmentDirectional.topStart,
          minWidth: math.max(constraints.maxWidth, miniWindowSize.width),
          maxWidth: math.max(constraints.maxWidth, miniWindowSize.width),
          minHeight: math.max(constraints.maxHeight, miniWindowSize.height),
          maxHeight: math.max(constraints.maxHeight, miniWindowSize.height),
          child: _view(context),
        ),
      ),
    );
  }

  Widget _view(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = AppTokens.of(context);
    final theme = Theme.of(context);
    return Focus(
      focusNode: _focus,
      onKeyEvent: _onKey,
      child: Material(
        key: const Key('mini-view'),
        color: tokens.panel,
        shape: Border.all(color: tokens.border),
        // The button lies beside the drag area, not in it, so that its
        // click doesn't wait to see whether it becomes a double-click.
        child: Stack(
          children: [
            Positioned.fill(
              child: MouseRegion(
                cursor: SystemMouseCursors.move,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onPanStart: (_) => widget.onDrag(),
                  child: Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(
                      Space.sm,
                      Space.xxs,
                      Space.sm + Space.xxs,
                      Space.sm,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // A double-click on the title row: rows below
                        // take single clicks, which a double-click there
                        // would hold back.
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onDoubleTap: widget.onExit,
                          child: Container(
                            height: _buttonSize,
                            padding: const EdgeInsetsDirectional.only(
                              start: Space.xs,
                            ),
                            child: Row(
                              children: [
                                Image.asset(
                                  'assets/icon/app_icon.png',
                                  width: 14,
                                  height: 14,
                                  filterQuality: FilterQuality.medium,
                                  excludeFromSemantics: true,
                                ),
                                const SizedBox(width: Space.iconGap),
                                Expanded(
                                  child: Text(
                                    'GlassTask',
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: tokens.muted,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const SizedBox(width: _buttonSize),
                              ],
                            ),
                          ),
                        ),
                        Expanded(
                          child: ListenableBuilder(
                            listenable: widget.controller,
                            builder: _rows,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            PositionedDirectional(
              top: Space.xxs,
              end: Space.xxs,
              child: IconButton(
                key: const Key('mini-view-exit'),
                onPressed: widget.onExit,
                icon: Icon(
                  Icons.open_in_full,
                  size: 15,
                  semanticLabel: l10n.miniViewExit,
                ),
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints.tightFor(
                  width: _buttonSize,
                  height: _buttonSize,
                ),
                padding: EdgeInsets.zero,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _rows(BuildContext context, Widget? _) {
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final colors = ChartColors.of(context);
    final controller = widget.controller;
    final latest = controller.latest;
    final gpus = controller.latestGpus;
    final gpu = gpus == null ? null : GpuPoint.of(0, gpus);
    final networks = controller.latestNetworks;
    final net = networks == null ? null : NetworkPoint.of(0, networks);
    // The network bar is measured against the busiest moment of the last
    // minute, rounded up, so it neither sits empty nor always full.
    final netPoints = controller.networkChart;
    final newest = netPoints.isEmpty ? 0 : netPoints.last.timestampMs;
    final netPeak = visibleRange(
      netPoints,
      newest - _networkScaleSpan.inMilliseconds,
      newest,
    ).fold(0.0, (m, p) => math.max(m, p.value));
    final netScale = niceBytesCeiling(
      math.max(netPeak, (net?.totalBytesPerSec ?? 0).toDouble()),
    );
    final memory = latest == null
        ? null
        : MonitorController.memoryPercent(latest);
    return Column(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        _MiniBar(
          key: const Key('mini-cpu'),
          onTap: () => widget.onOpen(OverviewChart.cpu),
          label: l10n.cpu,
          fraction: latest == null ? null : latest.cpuTotal / 100,
          value: latest == null ? '–' : formatPercent(latest.cpuTotal, locale),
          color: colors.cpu,
        ),
        _MiniBar(
          key: const Key('mini-memory'),
          onTap: () => widget.onOpen(OverviewChart.memory),
          label: l10n.miniMemory,
          semanticLabel: l10n.memory,
          fraction: memory == null ? null : memory / 100,
          value: memory == null ? '–' : formatPercent(memory, locale),
          color: colors.memory,
        ),
        // Like the live panel: no row where the computer has no GPU.
        if ((gpus?.isNotEmpty ?? true) && (gpus == null || gpu != null))
          _MiniBar(
            key: const Key('mini-gpu'),
            onTap: () => widget.onOpen(OverviewChart.gpu),
            label: l10n.gpu,
            fraction: gpu == null ? null : gpu.percent / 100,
            value: gpu == null ? '–' : formatPercent(gpu.percent, locale),
            color: colors.gpu,
          ),
        if (networks?.isNotEmpty ?? true)
          _MiniBar(
            key: const Key('mini-network'),
            onTap: () => widget.onOpen(OverviewChart.network),
            label: l10n.network,
            fraction: net == null || netScale <= 0
                ? null
                : net.totalBytesPerSec / netScale,
            value: net == null
                ? '–'
                : l10n.perSecond(formatBytes(net.totalBytesPerSec, locale)),
            color: colors.network,
          ),
      ],
    );
  }
}

/// One resource: its name, a bar and the value, in fixed columns so that
/// nothing moves when the values change.
class _MiniBar extends StatelessWidget {
  const _MiniBar({
    super.key,
    required this.label,
    required this.fraction,
    required this.value,
    required this.color,
    required this.onTap,
    this.semanticLabel,
  });

  /// Opens the resource's chart in the full view.
  final VoidCallback onTap;

  final String label;

  /// The full name, where [label] is shortened.
  final String? semanticLabel;

  /// How full the bar is (0–1); `null` before the first reading.
  final double? fraction;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = ChartColors.of(context);
    return Semantics(
      label: semanticLabel ?? label,
      value: value,
      container: true,
      excludeSemantics: true,
      button: true,
      onTap: onTap,
      // No hint text on hover (it got in the way): the row lights up in
      // its resource's colour and the pointer becomes a hand.
      child: InkWell(
        onTap: onTap,
        mouseCursor: SystemMouseCursors.click,
        hoverColor: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(Radii.sm),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: Space.xs,
            vertical: Space.xxs,
          ),
          child: Row(
            children: [
              SizedBox(
                width: 64,
                child: Text(
                  label,
                  style: theme.textTheme.labelMedium,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Expanded(
                child: Container(
                  height: 6,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: colors.grid,
                    borderRadius: BorderRadius.circular(3),
                  ),
                  alignment: AlignmentDirectional.centerStart,
                  child: FractionallySizedBox(
                    widthFactor: (fraction ?? 0).clamp(0.0, 1.0),
                    heightFactor: 1,
                    child: ColoredBox(color: color),
                  ),
                ),
              ),
              SizedBox(
                width: 72,
                child: Text(
                  value,
                  textAlign: TextAlign.end,
                  maxLines: 1,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
