import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../model/storage.dart';
import '../util/format.dart';
import 'design.dart';
import 'space_chart.dart';

/// The shortest span the drive's fill level can be zoomed into.
const minSpaceZoom = Duration(minutes: 15);

/// Shows how full a drive was over time, large: a range to choose, and the
/// chart to zoom into by dragging across it or with Ctrl + wheel. Each
/// zoom reads the span again, in finer steps than the whole range has.
Future<void> showSpaceDialog(
  BuildContext context, {
  required String drive,
  required SpaceRange range,
  required int Function() now,
  required Future<List<SpacePointInfo>> Function(int fromMs, int toMs) load,
}) => showDialog<void>(
  context: context,
  builder: (context) {
    final size = MediaQuery.sizeOf(context);
    final body = SpaceView(drive: drive, range: range, now: now, load: load);
    if (size.width < 700) return Dialog.fullscreen(child: body);
    return Dialog(
      insetPadding: const EdgeInsets.all(Space.xl),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: math.min(1100, size.width - 2 * Space.xl),
        height: math.min(640, size.height - 2 * Space.xl),
        child: body,
      ),
    );
  },
);

/// The large view of a drive's fill level (see [showSpaceDialog]).
class SpaceView extends StatefulWidget {
  const SpaceView({
    super.key,
    required this.drive,
    required this.range,
    required this.now,
    required this.load,
  });

  final String drive;
  final SpaceRange range;
  final int Function() now;
  final Future<List<SpacePointInfo>> Function(int fromMs, int toMs) load;

  @override
  State<SpaceView> createState() => _SpaceViewState();
}

class _SpaceViewState extends State<SpaceView> {
  late SpaceRange _range = widget.range;

  /// The end of the range: when it was chosen.
  late int _nowMs = widget.now();

  /// Where the range starts; for [SpaceRange.all] the first value, once
  /// read.
  int _rangeFrom = 0;

  /// The zoomed span; `null` shows the whole range.
  (int, int)? _zoom;

  /// What is shown, and its points; `null` while first read.
  (int, int) _shown = (0, 0);
  List<SpacePointInfo>? _points;

  /// Counts reads, so an older one finishing late is dropped.
  int _reads = 0;

  @override
  void initState() {
    super.initState();
    _chooseRange(_range);
  }

  void _chooseRange(SpaceRange range) {
    _range = range;
    _nowMs = widget.now();
    _rangeFrom = range.fromAt(_nowMs);
    _zoom = null;
    unawaited(_read());
  }

  int get _fullSpan => math.max(_nowMs - _rangeFrom, 1);

  Future<void> _read() async {
    final read = ++_reads;
    final (from, to) = _zoom ?? (_rangeFrom, _nowMs);
    final points = await widget.load(from, to);
    if (!mounted || read != _reads) return;
    setState(() {
      // "Everything": the range starts with the first value there is.
      if (_zoom == null && _rangeFrom <= 0 && points.isNotEmpty) {
        _rangeFrom = math.min(points.first.atMs, _nowMs - 1);
      }
      _shown = _zoom ?? (_rangeFrom, _nowMs);
      _points = points;
    });
  }

  /// Shows [fromMs] to [toMs] (at least [minSpaceZoom], inside the range);
  /// as long as the range: the whole range.
  void _zoomTo(int fromMs, int toMs) {
    final full = _fullSpan;
    final span = (toMs - fromMs).clamp(minSpaceZoom.inMilliseconds, full);
    if (span >= full) {
      _resetZoom();
      return;
    }
    final mid = fromMs + (toMs - fromMs) ~/ 2;
    final from = (mid - span ~/ 2).clamp(_rangeFrom, _nowMs - span);
    setState(() {
      _zoom = (from, from + span);
      _shown = _zoom!;
    });
    unawaited(_read());
  }

  /// Ctrl + wheel: zooms by [factor] around [anchorMs], which stays under
  /// the pointer.
  void _zoomAt(int anchorMs, double factor) {
    final (from, to) = _shown;
    _zoomTo(
      anchorMs - ((anchorMs - from) * factor).round(),
      anchorMs + ((to - anchorMs) * factor).round(),
    );
  }

  /// The wheel, while zoomed: moves the span through the range.
  bool _panBy(int deltaMs) {
    final zoom = _zoom;
    if (zoom == null || deltaMs == 0) return false;
    final span = zoom.$2 - zoom.$1;
    final from = (zoom.$1 + deltaMs).clamp(_rangeFrom, _nowMs - span);
    if (from == zoom.$1) return false;
    setState(() {
      _zoom = (from, from + span);
      _shown = _zoom!;
    });
    unawaited(_read());
    return true;
  }

  void _resetZoom() {
    if (_zoom == null) return;
    setState(() {
      _zoom = null;
      _shown = (_rangeFrom, _nowMs);
    });
    unawaited(_read());
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.lg,
            Space.md,
            Space.sm,
            Space.xs,
          ),
          child: Row(
            children: [
              const Icon(Icons.storage),
              const SizedBox(width: Space.iconGap),
              Expanded(
                child: Text(
                  l10n.storageSpaceDialogTitle(widget.drive),
                  style: theme.textTheme.titleLarge,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              IconButton(
                key: const Key('storage-space-close'),
                tooltip: l10n.close,
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) => _body(context, box.maxHeight),
          ),
        ),
      ],
    );
  }

  /// The range, the status line, the chart (as tall as there is room for)
  /// and how the values are recorded.
  Widget _body(BuildContext context, double room) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = Localizations.localeOf(context).toString();
    final secondary = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final zoom = _zoom;
    final touch = switch (theme.platform) {
      TargetPlatform.android || TargetPlatform.iOS => true,
      _ => false,
    };
    String moment(int ms) => zoom != null && zoom.$2 - zoom.$1 <= 86400000
        ? formatDayTime(ms, locale)
        : formatDateTime(ms, locale);
    final points = _points;
    final chartHeight = (room - 210).clamp(200.0, 560.0);
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        Space.lg,
        Space.xs,
        Space.lg,
        Space.lg,
      ),
      children: [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: SegmentedToggle<SpaceRange>(
            key: const Key('storage-space-dialog-range'),
            dense: true,
            options: [
              for (final r in SpaceRange.values)
                ToggleOption(r, switch (r) {
                  SpaceRange.day => l10n.storageSpaceDay,
                  SpaceRange.week => l10n.storageSpaceWeek,
                  SpaceRange.month => l10n.storageSpaceMonth,
                  SpaceRange.year => l10n.storageSpaceYear,
                  SpaceRange.all => l10n.storageSpaceAll,
                }, key: Key('storage-space-dialog-range-${r.name}')),
            ],
            selected: _range,
            onChanged: (r) => setState(() => _chooseRange(r)),
          ),
        ),
        const SizedBox(height: Space.sm),
        // One status line whose text changes: zooming moves nothing.
        SizedBox(
          height: 36,
          child: Row(
            children: [
              Icon(
                zoom != null
                    ? Icons.zoom_in
                    : touch
                    ? Icons.touch_app_outlined
                    : Icons.mouse_outlined,
                size: 18,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: Space.iconGap),
              Expanded(
                child: Text(
                  zoom != null
                      ? l10n.zoomedStatus(
                          l10n.zoomedTo(moment(zoom.$1), moment(zoom.$2)),
                        )
                      : touch
                      ? l10n.storageSpaceZoomHintTouch
                      : l10n.storageSpaceZoomHint,
                  key: const Key('storage-space-status'),
                  style: theme.textTheme.bodySmall,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (zoom != null)
                TextButton.icon(
                  key: const Key('storage-space-zoom-reset'),
                  onPressed: _resetZoom,
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 32),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    visualDensity: VisualDensity.compact,
                  ),
                  icon: const Icon(Icons.zoom_out, size: 18),
                  label: Text(l10n.zoomReset),
                ),
            ],
          ),
        ),
        const SizedBox(height: Space.sm),
        // Same height whether read yet or not.
        SizedBox(
          height: 22 + 8 + chartHeight + 18,
          child: points == null
              ? null
              : SpaceChart(
                  key: const Key('storage-space-large'),
                  points: points,
                  fromMs: _shown.$1,
                  toMs: _shown.$2,
                  height: chartHeight,
                  detailed: true,
                  onZoom: _zoomTo,
                  onZoomAt: _zoomAt,
                  onPan: _panBy,
                ),
        ),
        const SizedBox(height: Space.md),
        Text(
          l10n.storageSpaceRecordingNote,
          key: const Key('storage-space-note'),
          style: secondary,
        ),
      ],
    );
  }
}
