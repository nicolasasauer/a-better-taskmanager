import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../model/sample_history.dart';
import '../rust/api/monitor.dart';
import '../util/format.dart';
import 'chart_colors.dart';
import 'live_area_chart.dart';

/// Overview of system-wide CPU and memory usage with a 60-second history.
class DashboardPage extends StatefulWidget {
  const DashboardPage({
    super.key,
    required this.samples,
    required this.sampleInterval,
    this.historyLength = 120,
  });

  final Stream<SystemSample> samples;
  final Duration sampleInterval;
  final int historyLength;

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  late final SampleHistory<SystemSample> _history = SampleHistory(
    widget.historyLength,
  );
  StreamSubscription<SystemSample>? _subscription;
  Object? _error;

  // Cached per sample so the chart painters only repaint on new data.
  List<double> _cpu = const [];
  List<double> _memory = const [];

  @override
  void initState() {
    super.initState();
    _subscription = widget.samples.listen(
      (sample) => setState(() {
        _history.add(sample);
        final all = _history.toList();
        _cpu = [for (final s in all) s.cpuTotal];
        _memory = [for (final s in all) _memoryPercent(s)];
      }),
      onError: (Object e) => setState(() => _error = e),
    );
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  static double _memoryPercent(SystemSample s) => s.memoryTotalBytes == 0
      ? 0
      : s.memoryUsedBytes / s.memoryTotalBytes * 100;

  String _ago(int index) {
    final samplesAgo = _history.length - 1 - index;
    final seconds = (samplesAgo * widget.sampleInterval.inMilliseconds / 1000)
        .round();
    return seconds == 0 ? 'jetzt' : 'vor $seconds s';
  }

  @override
  Widget build(BuildContext context) {
    final colors = ChartColors.of(context);
    final latest = _history.latest;

    return Scaffold(
      appBar: AppBar(title: const Text('a better taskmanager')),
      body: _error != null
          ? _ErrorView(error: _error!)
          : latest == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    _StatTile(
                      key: const Key('stat-cpu'),
                      label: 'CPU',
                      value: formatPercent(latest.cpuTotal),
                      color: colors.cpu,
                    ),
                    _StatTile(
                      key: const Key('stat-memory'),
                      label: 'Arbeitsspeicher',
                      value: formatPercent(_memoryPercent(latest)),
                      detail:
                          '${formatBytes(latest.memoryUsedBytes)} von '
                          '${formatBytes(latest.memoryTotalBytes)}',
                      color: colors.memory,
                    ),
                    _StatTile(
                      label: 'Prozesse',
                      value: '${latest.processCount}',
                    ),
                    _StatTile(
                      label: 'Logische Kerne',
                      value: '${latest.cpuPerCore.length}',
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                _ChartCard(
                  title: 'CPU-Auslastung',
                  child: LiveAreaChart(
                    values: _cpu,
                    capacity: widget.historyLength,
                    color: colors.cpu,
                    sampleInterval: widget.sampleInterval,
                    tooltipBuilder: (i) =>
                        '${_ago(i)} · ${formatPercent(_cpu[i])}',
                  ),
                ),
                const SizedBox(height: 16),
                _ChartCard(
                  title: 'Arbeitsspeicher',
                  child: LiveAreaChart(
                    values: _memory,
                    capacity: widget.historyLength,
                    color: colors.memory,
                    sampleInterval: widget.sampleInterval,
                    tooltipBuilder: (i) {
                      final s = _history.toList()[i];
                      return '${_ago(i)} · '
                          '${formatBytes(s.memoryUsedBytes)}';
                    },
                  ),
                ),
                const SizedBox(height: 16),
                _CoreGrid(perCore: latest.cpuPerCore, color: colors.cpu),
              ],
            ),
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    super.key,
    required this.label,
    required this.value,
    this.detail,
    this.color,
  });

  final String label;
  final String value;
  final String? detail;

  /// Identity marker linking the tile to its chart.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return ConstrainedBox(
      constraints: const BoxConstraints.tightFor(width: 200)
          .copyWith(minHeight: 110, maxHeight: double.infinity),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (color != null) ...[
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: color,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      style: text.labelMedium,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(value, style: text.headlineMedium),
              if (detail != null) Text(detail!, style: text.bodySmall),
            ],
          ),
        ),
      ),
    );
  }
}

class _ChartCard extends StatelessWidget {
  const _ChartCard({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            SizedBox(height: 180, child: child),
          ],
        ),
      ),
    );
  }
}

/// Per-core usage as small meters, all in the CPU hue.
class _CoreGrid extends StatelessWidget {
  const _CoreGrid({required this.perCore, required this.color});

  final List<double> perCore;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final colors = ChartColors.of(context);
    final text = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Auslastung pro Kern', style: text.titleMedium),
            const SizedBox(height: 8),
            Wrap(
              spacing: 16,
              runSpacing: 8,
              children: [
                for (var i = 0; i < perCore.length; i++)
                  SizedBox(
                    width: 150,
                    child: Row(
                      children: [
                        SizedBox(
                          width: 44,
                          child: Text('#$i', style: text.labelSmall),
                        ),
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: LinearProgressIndicator(
                              value: (perCore[i] / 100).clamp(0, 1),
                              minHeight: 8,
                              color: color,
                              backgroundColor: colors.grid,
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 44,
                          child: Text(
                            formatPercent(perCore[i]),
                            textAlign: TextAlign.right,
                            style: text.labelSmall,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.error});

  final Object error;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, size: 48),
            const SizedBox(height: 12),
            const Text('Systemdaten konnten nicht gelesen werden.'),
            const SizedBox(height: 4),
            Text('$error', style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}
