import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../model/monitor_controller.dart';
import '../model/process_arrangement.dart';
import '../rust/api/monitor.dart';
import '../util/format.dart';
import 'chart_colors.dart';

/// Searchable, sortable list of all processes.
///
/// While the pointer is over the list, the row order is frozen (values keep
/// updating), so rows don't jump away while the user is aiming at one.
class ProcessesPage extends StatefulWidget {
  const ProcessesPage({super.key, required this.controller});

  final MonitorController controller;

  @override
  State<ProcessesPage> createState() => _ProcessesPageState();
}

class _ProcessesPageState extends State<ProcessesPage> {
  final _search = TextEditingController();
  ProcessSortKey _sortKey = ProcessSortKey.cpu;
  bool _descending = true;
  bool _hovering = false;
  List<int>? _frozenOrder;
  bool _refreezeAfterSort = false;
  List<ProcessSample> _lastShown = const [];

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _sortBy(ProcessSortKey key) {
    setState(() {
      if (_sortKey == key) {
        _descending = !_descending;
      } else {
        _sortKey = key;
        // Text columns ascending, numbers descending (biggest first).
        _descending = key != ProcessSortKey.name;
      }
      // An explicit sort always applies; while hovering, the new order is
      // frozen again right after it has been computed.
      _frozenOrder = null;
      _refreezeAfterSort = _hovering;
    });
  }

  void _setHovering(bool hovering) {
    setState(() {
      _hovering = hovering;
      _frozenOrder = hovering ? [for (final p in _lastShown) p.pid] : null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return ValueListenableBuilder<List<ProcessSample>?>(
      valueListenable: widget.controller.processes,
      builder: (context, processes, _) {
        if (widget.controller.error != null) {
          return const SizedBox.shrink();
        }
        if (processes == null) {
          return const Center(child: CircularProgressIndicator());
        }
        final shown = arrangeProcesses(
          processes,
          query: _search.text,
          sortKey: _sortKey,
          descending: _descending,
          frozenOrder: _frozenOrder,
        );
        if (_refreezeAfterSort) {
          _frozenOrder = [for (final p in shown) p.pid];
          _refreezeAfterSort = false;
        }
        _lastShown = shown;
        final showGpu = processes.any((p) => p.gpuPercent != null);
        final memoryTotal = widget.controller.latest?.memoryTotalBytes ?? 0;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('process-search'),
                      controller: _search,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        prefixIcon: const Icon(Icons.search),
                        hintText: l10n.searchProcessesHint,
                        isDense: true,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Text(
                    l10n.processesShown(shown.length, processes.length),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            _HeaderRow(
              sortKey: _sortKey,
              descending: _descending,
              onSort: _sortBy,
              showGpu: showGpu,
              frozen: _hovering,
            ),
            const Divider(height: 1),
            Expanded(
              child: shown.isEmpty
                  ? Center(child: Text(l10n.noProcessesMatch(_search.text)))
                  : MouseRegion(
                      onEnter: (_) => _setHovering(true),
                      onExit: (_) => _setHovering(false),
                      child: ListView.builder(
                        key: const Key('process-list'),
                        itemCount: shown.length,
                        itemExtent: 36,
                        itemBuilder: (context, i) => _ProcessRow(
                          process: shown[i],
                          memoryTotal: memoryTotal,
                          showGpu: showGpu,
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

/// Column widths shared by the header and the rows.
class _Cols {
  static const pid = 72.0;
  static const cpu = 96.0;
  static const memory = 120.0;
  static const disk = 112.0;
  static const gpu = 80.0;
  static const padding = EdgeInsets.symmetric(horizontal: 16);
}

class _HeaderRow extends StatelessWidget {
  const _HeaderRow({
    required this.sortKey,
    required this.descending,
    required this.onSort,
    required this.showGpu,
    required this.frozen,
  });

  final ProcessSortKey sortKey;
  final bool descending;
  final ValueChanged<ProcessSortKey> onSort;
  final bool showGpu;
  final bool frozen;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    Widget cell(String label, ProcessSortKey key, {double? width}) {
      final active = key == sortKey;
      final text = Theme.of(context).textTheme.labelMedium;
      final content = InkWell(
        key: Key('sort-${key.name}'),
        onTap: () => onSort(key),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            mainAxisAlignment: width == null
                ? MainAxisAlignment.start
                : MainAxisAlignment.end,
            children: [
              Flexible(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: active
                      ? text?.copyWith(fontWeight: FontWeight.bold)
                      : text,
                ),
              ),
              if (active)
                Icon(
                  descending ? Icons.arrow_downward : Icons.arrow_upward,
                  size: 14,
                ),
            ],
          ),
        ),
      );
      return width == null
          ? Expanded(child: content)
          : SizedBox(width: width, child: content);
    }

    return Padding(
      padding: _Cols.padding,
      child: Row(
        children: [
          cell(l10n.columnName, ProcessSortKey.name),
          if (frozen)
            Tooltip(
              message: l10n.sortingPausedTooltip,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  children: [
                    const Icon(Icons.pause, size: 14),
                    const SizedBox(width: 2),
                    Text(
                      l10n.sortingPaused,
                      key: const Key('sorting-paused'),
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                  ],
                ),
              ),
            ),
          cell(l10n.columnPid, ProcessSortKey.pid, width: _Cols.pid),
          cell(l10n.columnCpu, ProcessSortKey.cpu, width: _Cols.cpu),
          cell(l10n.columnMemory, ProcessSortKey.memory, width: _Cols.memory),
          cell(l10n.columnDisk, ProcessSortKey.disk, width: _Cols.disk),
          if (showGpu)
            cell(l10n.columnGpu, ProcessSortKey.gpu, width: _Cols.gpu),
        ],
      ),
    );
  }
}

class _ProcessRow extends StatelessWidget {
  const _ProcessRow({
    required this.process,
    required this.memoryTotal,
    required this.showGpu,
  });

  final ProcessSample process;
  final int memoryTotal;
  final bool showGpu;

  @override
  Widget build(BuildContext context) {
    final colors = ChartColors.of(context);
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final text = Theme.of(context).textTheme.bodyMedium;
    final p = process;
    final disk = diskBytesPerSec(p);
    final gpu = p.gpuPercent;

    return Tooltip(
      message: p.exePath ?? p.name,
      waitDuration: const Duration(milliseconds: 600),
      child: Padding(
        padding: _Cols.padding,
        child: Row(
          children: [
            Expanded(
              child: Text(p.name, overflow: TextOverflow.ellipsis, style: text),
            ),
            SizedBox(
              width: _Cols.pid,
              child: Text('${p.pid}', textAlign: TextAlign.right, style: text),
            ),
            SizedBox(
              width: _Cols.cpu,
              child: _BarCell(
                fraction: p.cpuPercent / 100,
                color: colors.cpu,
                label: formatPercentPrecise(p.cpuPercent, locale),
              ),
            ),
            SizedBox(
              width: _Cols.memory,
              child: _BarCell(
                fraction: memoryTotal == 0 ? 0 : p.memoryBytes / memoryTotal,
                color: colors.memory,
                label: formatBytes(p.memoryBytes, locale),
              ),
            ),
            SizedBox(
              width: _Cols.disk,
              child: Text(
                disk == 0 ? '–' : l10n.perSecond(formatBytes(disk, locale)),
                textAlign: TextAlign.right,
                style: text,
              ),
            ),
            if (showGpu)
              SizedBox(
                width: _Cols.gpu,
                child: Text(
                  gpu == null ? '–' : formatPercentPrecise(gpu, locale),
                  textAlign: TextAlign.right,
                  style: text,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A right-aligned value with a thin bar underneath showing its share.
class _BarCell extends StatelessWidget {
  const _BarCell({
    required this.fraction,
    required this.color,
    required this.label,
  });

  final double fraction;
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = ChartColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(left: 12),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            label,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.fade,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 2),
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: LinearProgressIndicator(
              value: fraction.clamp(0, 1).toDouble(),
              minHeight: 3,
              color: color,
              backgroundColor: colors.grid,
            ),
          ),
        ],
      ),
    );
  }
}
