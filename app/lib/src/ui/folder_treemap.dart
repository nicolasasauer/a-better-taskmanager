import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../rust/api/storage.dart';
import '../util/format.dart';
import 'chart_colors.dart';

/// Lays out [values] (largest first) in [bounds] as rectangles whose areas
/// are in proportion, as square as possible (the "squarified" treemap of
/// Bruls, Huizing and van Wijk). Returns one rectangle per value, in order.
@visibleForTesting
List<Rect> squarify(List<double> values, Rect bounds) {
  final out = List<Rect>.filled(values.length, Rect.zero);
  final total = values.fold(0.0, (s, v) => s + v);
  if (total <= 0 || bounds.isEmpty) return out;
  final scale = bounds.width * bounds.height / total;
  var rest = bounds;
  var i = 0;
  while (i < values.length) {
    final side = math.min(rest.width, rest.height);
    // Grow the row while that makes its worst aspect ratio better.
    var end = i + 1;
    double worst(int from, int to) {
      final areas = [for (var k = from; k < to; k++) values[k] * scale];
      final sum = areas.fold(0.0, (s, a) => s + a);
      if (sum <= 0) return double.infinity;
      final maxA = areas.reduce(math.max), minA = areas.reduce(math.min);
      return math.max(
        side * side * maxA / (sum * sum),
        sum * sum / (side * side * math.max(minA, 1e-9)),
      );
    }

    while (end < values.length && worst(i, end + 1) <= worst(i, end)) {
      end++;
    }
    final rowArea = [for (var k = i; k < end; k++) values[k] * scale]
        .fold(0.0, (s, a) => s + a);
    if (rest.width >= rest.height) {
      // A column along the left edge.
      final w = rowArea / rest.height;
      var y = rest.top;
      for (var k = i; k < end; k++) {
        final h = values[k] * scale / w;
        out[k] = Rect.fromLTWH(rest.left, y, w, h);
        y += h;
      }
      rest = Rect.fromLTRB(rest.left + w, rest.top, rest.right, rest.bottom);
    } else {
      // A row along the top edge.
      final h = rowArea / rest.width;
      var x = rest.left;
      for (var k = i; k < end; k++) {
        final w = values[k] * scale / h;
        out[k] = Rect.fromLTWH(x, rest.top, w, h);
        x += w;
      }
      rest = Rect.fromLTRB(rest.left, rest.top + h, rest.right, rest.bottom);
    }
    i = end;
  }
  return out;
}

/// One rectangle of the map: a folder, or the files directly in a folder.
class _Tile {
  _Tile(
    this.rect,
    this.name,
    this.path,
    this.size,
    this.id,
    this.depth,
    this.hue,
  );

  final Rect rect;
  final String name;
  final String path;
  final int size;

  /// The folder to open; `null` for the files directly in a folder.
  final int? id;
  final int depth;
  final int hue;
}

/// The current folder as a map: each sub-folder is a rectangle as large as
/// the space it takes, with its own sub-folders inside, a few levels deep;
/// the files directly in a folder are a grey rectangle of their own. Click
/// a folder to open it.
class FolderTreemap extends StatefulWidget {
  const FolderTreemap({
    super.key,
    required this.folder,
    required this.lookup,
    required this.onOpen,
    this.height = 320,
    this.depth = 3,
  });

  final FolderInfo folder;

  /// The folder with this ID, for the levels below.
  final FolderInfo? Function(int id) lookup;
  final ValueChanged<int> onOpen;
  final double height;

  /// How many levels are drawn.
  final int depth;

  @override
  State<FolderTreemap> createState() => _FolderTreemapState();
}

class _FolderTreemapState extends State<FolderTreemap> {
  _Tile? _hovered;
  List<_Tile> _tiles = const [];

  /// What [_tiles] were laid out for.
  (int, Size, String)? _laidOut;

  static const _header = 16.0;
  static const _minSide = 6.0;

  String _join(String parent, String name) =>
      parent.endsWith('/') || parent.endsWith(r'\')
      ? '$parent$name'
      : '$parent${parent.contains(r'\') ? r'\' : '/'}$name';

  List<_Tile> _layout(Size size, String filesLabel) {
    final tiles = <_Tile>[];
    void place(FolderInfo folder, Rect area, int depth, int? hue) {
      final entries = <(String, int, int?, bool)>[
        for (final c in folder.children)
          if (c.size > 0) (c.name, c.size, c.id, c.hasChildren),
        if (folder.ownSize > 0) (filesLabel, folder.ownSize, null, false),
      ]..sort((a, b) => b.$2.compareTo(a.$2));
      final rects = squarify([for (final e in entries) e.$2.toDouble()], area);
      for (final (k, (name, bytes, id, hasChildren)) in entries.indexed) {
        final r = rects[k].deflate(1);
        if (r.width < _minSide || r.height < _minSide) continue;
        final h = hue ?? (id == null ? -1 : k);
        final tile = _Tile(
          r,
          name,
          id == null ? folder.path : _join(folder.path, name),
          bytes,
          id,
          depth,
          id == null ? -1 : h,
        );
        tiles.add(tile);
        // Room for the level below, under a header with the name.
        if (id != null &&
            hasChildren &&
            depth + 1 < widget.depth &&
            r.width > 48 &&
            r.height > _header + 24) {
          final sub = widget.lookup(id);
          if (sub != null) {
            place(
              sub,
              Rect.fromLTRB(
                r.left + 2,
                r.top + _header,
                r.right - 2,
                r.bottom - 2,
              ),
              depth + 1,
              h,
            );
          }
        }
      }
    }

    place(widget.folder, Offset.zero & size, 0, null);
    return tiles;
  }

  _Tile? _at(Offset p) {
    _Tile? found;
    for (final t in _tiles) {
      if (t.rect.contains(p)) found = t; // deeper tiles come later
    }
    return found;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final theme = Theme.of(context);
    final colors = ChartColors.of(context);
    final hovered = _hovered;
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, widget.height);
        final key = (widget.folder.id, size, l10n.storageFilesHere);
        if (key != _laidOut) {
          _tiles = _layout(size, l10n.storageFilesHere);
          _laidOut = key;
          _hovered = null;
        }
        final muted = theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // What the pointer is on; one line, so the map doesn't move.
            SizedBox(
              height: 20,
              child: Text(
                hovered == null
                    ? l10n.storageTreemapHint
                    : '${hovered.path} · ${formatBytes(hovered.size, locale)}',
                key: const Key('storage-treemap-caption'),
                style: hovered == null ? muted : theme.textTheme.bodySmall,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(height: 4),
            MouseRegion(
              onHover: (e) {
                final t = _at(e.localPosition);
                if (!identical(t, _hovered)) setState(() => _hovered = t);
              },
              onExit: (_) => setState(() => _hovered = null),
              cursor: hovered?.id != null
                  ? SystemMouseCursors.click
                  : MouseCursor.defer,
              child: GestureDetector(
                onTapUp: (e) {
                  // A click opens the folder under the pointer.
                  final t = _at(e.localPosition);
                  if (t?.id case final id?) widget.onOpen(id);
                },
                child: Semantics(
                  label: l10n.storageTreemapLabel,
                  child: CustomPaint(
                    key: const Key('storage-treemap'),
                    size: size,
                    painter: _TreemapPainter(
                      tiles: _tiles,
                      hovered: hovered,
                      palette: [
                        colors.cpu,
                        colors.memory,
                        colors.disk,
                        colors.network,
                        colors.gpu,
                      ],
                      files: colors.textSecondary,
                      surface: colors.surface,
                      text: theme.textTheme.labelSmall!,
                      size: (b) => formatBytes(b, locale),
                      dark: theme.brightness == Brightness.dark,
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _TreemapPainter extends CustomPainter {
  _TreemapPainter({
    required this.tiles,
    required this.hovered,
    required this.palette,
    required this.files,
    required this.surface,
    required this.text,
    required this.size,
    required this.dark,
  });

  final List<_Tile> tiles;
  final _Tile? hovered;
  final List<Color> palette;
  final Color files;
  final Color surface;
  final TextStyle text;
  final String Function(int) size;
  final bool dark;

  @override
  void paint(Canvas canvas, Size _) {
    for (final t in tiles) {
      final base = t.hue < 0 ? files : palette[t.hue % palette.length];
      // Deeper levels lighter (darker in dark mode), so nesting shows.
      final alpha = math.max(0.25, 0.85 - t.depth * 0.22);
      final fill = Color.alphaBlend(base.withValues(alpha: alpha), surface);
      final rr = RRect.fromRectAndRadius(t.rect, const Radius.circular(3));
      canvas.drawRRect(rr, Paint()..color = fill);
      if (identical(t, hovered)) {
        canvas.drawRRect(
          rr,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = dark ? Colors.white : Colors.black,
        );
      }
      // The name where it fits: at the top of a folder with levels inside,
      // otherwise with the size beneath.
      if (t.rect.width < 40 || t.rect.height < 14) continue;
      final onFill = fill.computeLuminance() > 0.45
          ? Colors.black.withValues(alpha: 0.85)
          : Colors.white.withValues(alpha: 0.92);
      final style = text.copyWith(color: onFill);
      final room = t.rect.width - 8;
      final roomy = t.rect.height >= 32;
      final label = roomy || t.rect.width < 120
          ? t.name
          : '${t.name} · ${size(t.size)}';
      final tp = TextPainter(
        text: TextSpan(text: label, style: style),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: room);
      tp.paint(canvas, t.rect.topLeft + const Offset(4, 2));
      final hasInner = tiles.any(
        (o) => o.depth == t.depth + 1 && t.rect.contains(o.rect.center),
      );
      if (roomy && !hasInner) {
        final sp = TextPainter(
          text: TextSpan(text: size(t.size), style: style),
          textDirection: TextDirection.ltr,
          maxLines: 1,
        )..layout(maxWidth: room);
        sp.paint(canvas, t.rect.topLeft + Offset(4, 2 + tp.height));
      }
    }
  }

  @override
  bool shouldRepaint(_TreemapPainter old) =>
      !identical(old.tiles, tiles) ||
      !identical(old.hovered, hovered) ||
      old.dark != dark ||
      old.surface != surface;
}
