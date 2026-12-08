import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../model/capabilities.dart';

/// Opens the page that shows what works on this computer.
Future<void> showCapabilitiesPage(
  BuildContext context, {
  CapabilitySource source = const RustCapabilitySource(),
}) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (context) => CapabilitiesPage(source: source),
  ),
);

/// Which features work on this computer, with the rights the app runs
/// with – and why the others don't (concept, section 3.1).
class CapabilitiesPage extends StatefulWidget {
  const CapabilitiesPage({super.key, required this.source, this.windows});

  final CapabilitySource source;

  /// Which words to use for elevated rights; the running platform if null.
  final bool? windows;

  @override
  State<CapabilitiesPage> createState() => _CapabilitiesPageState();
}

class _CapabilitiesPageState extends State<CapabilitiesPage> {
  CapabilityReport? _report;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    setState(() => _checking = true);
    final report = await widget.source.read();
    if (!mounted) return;
    setState(() {
      _report = report;
      _checking = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final secondary = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final os = (widget.windows ?? Platform.isWindows) ? 'windows' : 'linux';
    final report = _report;

    final children = <Widget>[
      Text(l10n.capTitle, style: theme.textTheme.headlineSmall),
      const SizedBox(height: 4),
      Text(l10n.capIntro, style: secondary),
      const SizedBox(height: 8),
      // Reserved, so the content doesn't jump while checking.
      SizedBox(
        height: 4,
        child: _checking ? const LinearProgressIndicator() : null,
      ),
      const SizedBox(height: 8),
      if (report != null) ...[
        _RightsCard(report: report, os: os),
        const SizedBox(height: 12),
        Text(
          l10n.capSummary(
            _count(report, CapabilityStatus.available),
            _count(report, CapabilityStatus.partial),
            _count(report, CapabilityStatus.missing),
          ),
          key: const Key('cap-summary'),
          style: theme.textTheme.titleSmall,
        ),
        const SizedBox(height: 4),
        for (final entry in report.entries) _Row(entry: entry, os: os),
      ],
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.capTitleShort),
        actions: [
          IconButton(
            key: const Key('cap-refresh'),
            tooltip: l10n.capCheckAgain,
            onPressed: _checking ? null : _check,
            icon: const Icon(Icons.refresh),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          for (final child in children)
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 900),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: child,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

int _count(CapabilityReport report, CapabilityStatus status) =>
    report.entries.where((e) => e.status == status).length;

bool _needsRights(CapabilityEntry e) =>
    e.reason == CapabilityReason.needsAdmin ||
    e.reason == CapabilityReason.someNeedAdmin ||
    e.reason == CapabilityReason.ownProcessesOnly ||
    e.reason == CapabilityReason.userServicesOnly;

class _RightsCard extends StatelessWidget {
  const _RightsCard({required this.report, required this.os});

  final CapabilityReport report;
  final String os;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final hint = !report.elevated && report.entries.any(_needsRights);
    return Card(
      key: const Key('cap-rights'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              report.elevated
                  ? Icons.admin_panel_settings
                  : Icons.person_outline,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    report.elevated
                        ? l10n.capRunningElevated(os)
                        : l10n.capRunningStandard(os),
                    style: theme.textTheme.titleMedium,
                  ),
                  if (hint) ...[
                    const SizedBox(height: 4),
                    Text(
                      l10n.capElevateHint(os),
                      key: const Key('cap-elevate-hint'),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.entry, required this.os});

  final CapabilityEntry entry;
  final String os;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    // Status is told by icon shape and word, not by colour alone.
    final (icon, color, word) = switch (entry.status) {
      CapabilityStatus.available => (
        Icons.check_circle,
        colors.primary,
        l10n.capAvailable,
      ),
      CapabilityStatus.partial => (
        Icons.timelapse,
        colors.tertiary,
        l10n.capPartial,
      ),
      CapabilityStatus.missing => (
        Icons.remove_circle_outline,
        colors.onSurfaceVariant,
        l10n.capMissing,
      ),
    };
    final reason = _reason(l10n, entry.reason, os);
    return Padding(
      key: Key('cap-${entry.feature.name}'),
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _feature(l10n, entry.feature),
                  style: theme.textTheme.bodyLarge,
                ),
                Text(
                  reason == null ? word : '$word · $reason',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String _feature(AppLocalizations l10n, CapabilityFeature f) => switch (f) {
  CapabilityFeature.systemTotals => l10n.capSystemTotals,
  CapabilityFeature.processList => l10n.capProcessList,
  CapabilityFeature.otherProcessDetails => l10n.capOtherProcessDetails,
  CapabilityFeature.diskIoPerProcess => l10n.capDiskIoPerProcess,
  CapabilityFeature.connectionsPerProcess => l10n.capConnectionsPerProcess,
  CapabilityFeature.fileLocks => l10n.capFileLocks,
  CapabilityFeature.gpuPerProcess => l10n.capGpuPerProcess,
  CapabilityFeature.endOtherProcesses => l10n.capEndOtherProcesses,
  CapabilityFeature.servicesView => l10n.capServicesView,
  CapabilityFeature.servicesControl => l10n.capServicesControl,
  CapabilityFeature.startupChange => l10n.capStartupChange,
  CapabilityFeature.storageScan => l10n.capStorageScan,
  CapabilityFeature.storageFast => l10n.capStorageFast,
  CapabilityFeature.fileLevelIo => l10n.capFileLevelIo,
  CapabilityFeature.bandwidthPerProcess => l10n.capBandwidthPerProcess,
  CapabilityFeature.backgroundHistory => l10n.capBackgroundHistory,
  CapabilityFeature.remoteAccess => l10n.capRemoteAccess,
};

String? _reason(AppLocalizations l10n, CapabilityReason r, String os) =>
    switch (r) {
      CapabilityReason.none => null,
      CapabilityReason.needsAdmin => l10n.capReasonNeedsAdmin(os),
      CapabilityReason.someNeedAdmin => l10n.capReasonSomeNeedAdmin(os),
      CapabilityReason.ownProcessesOnly => l10n.capReasonOwnProcessesOnly,
      CapabilityReason.userServicesOnly => l10n.capReasonUserServicesOnly,
      CapabilityReason.driverDependent => l10n.capReasonDriverDependent,
      CapabilityReason.noGpu => l10n.capReasonNoGpu,
      CapabilityReason.noServiceManager => l10n.capReasonNoServiceManager,
      CapabilityReason.needsService => l10n.capReasonNeedsService,
    };
