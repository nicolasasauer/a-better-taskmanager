import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../model/capabilities.dart';
import 'design.dart';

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
  const CapabilitiesPage({
    super.key,
    required this.source,
    this.windows,
    this.startDelay = const Duration(seconds: 2),
  });

  final CapabilitySource source;

  /// How long a freshly installed service gets to report before the page
  /// checks again.
  final Duration startDelay;

  /// Which words to use for elevated rights; the running platform if null.
  final bool? windows;

  @override
  State<CapabilitiesPage> createState() => _CapabilitiesPageState();
}

class _CapabilitiesPageState extends State<CapabilitiesPage> {
  CapabilityReport? _report;
  AgentInfo? _agent;
  bool _checking = false;
  bool _agentBusy = false;
  String? _agentMessage;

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
      _agent = widget.source.agentInfo();
      _checking = false;
    });
  }

  Future<void> _agentAction({required bool install}) async {
    final l10n = AppLocalizations.of(context);
    if (!install) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          key: const Key('agent-remove-confirm'),
          title: Text(l10n.agentRemoveTitle),
          content: Text(l10n.agentRemoveBody),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              key: const Key('agent-remove-ok'),
              onPressed: () => Navigator.pop(context, true),
              child: Text(l10n.agentRemove),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    setState(() {
      _agentBusy = true;
      _agentMessage = null;
    });
    final result = install
        ? await widget.source.installAgent()
        : await widget.source.uninstallAgent();
    if (result.status == AgentActionStatus.done && install) {
      await Future<void>.delayed(widget.startDelay);
    }
    if (!mounted) return;
    setState(() {
      _agentBusy = false;
      _agentMessage = switch (result.status) {
        AgentActionStatus.done => null,
        AgentActionStatus.declined => l10n.agentDeclined,
        AgentActionStatus.notBundled => l10n.agentNotBundled,
        AgentActionStatus.failed => l10n.agentFailed(result.message ?? '?'),
      };
    });
    await _check();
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
      const SizedBox(height: Space.xs),
      Text(l10n.capIntro, style: secondary),
      const SizedBox(height: Space.sm),
      // Reserved, so the content doesn't jump while checking.
      SizedBox(
        height: 4,
        child: _checking ? const LinearProgressIndicator() : null,
      ),
      const SizedBox(height: Space.sm),
      if (report != null) ...[
        _RightsCard(report: report, os: os),
        const SizedBox(height: Space.sm),
        if (_agent case final agent?)
          _AgentCard(
            agent: agent,
            os: os,
            busy: _agentBusy,
            message: _agentMessage,
            onInstall: () => _agentAction(install: true),
            onRemove: () => _agentAction(install: false),
          ),
        const SizedBox(height: Space.md),
        Text(
          l10n.capSummary(
            _count(report, CapabilityStatus.available),
            _count(report, CapabilityStatus.partial),
            _count(report, CapabilityStatus.missing),
          ),
          key: const Key('cap-summary'),
          style: theme.textTheme.titleSmall,
        ),
        const SizedBox(height: Space.xs),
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
          const SizedBox(width: Space.sm),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(Space.lg),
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
        padding: const EdgeInsets.all(Space.lg),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              report.elevated
                  ? Icons.admin_panel_settings
                  : Icons.person_outline,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(width: Space.md),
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
                    const SizedBox(height: Space.xs),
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

class _AgentCard extends StatelessWidget {
  const _AgentCard({
    required this.agent,
    required this.os,
    required this.busy,
    required this.message,
    required this.onInstall,
    required this.onRemove,
  });

  final AgentInfo agent;
  final String os;
  final bool busy;
  final String? message;
  final VoidCallback onInstall;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final (icon, color, state) = switch (agent.state) {
      AgentRunState.running => (
        Icons.check_circle,
        colors.primary,
        l10n.agentRunning,
      ),
      AgentRunState.stopped => (
        Icons.pause_circle_outline,
        colors.tertiary,
        l10n.agentStopped,
      ),
      AgentRunState.notInstalled => (
        Icons.remove_circle_outline,
        colors.onSurfaceVariant,
        l10n.agentNotInstalled,
      ),
    };
    final installed = agent.state != AgentRunState.notInstalled;
    final canInstall = agent.bundled && !busy;
    final spinner = const SizedBox.square(
      dimension: 16,
      child: CircularProgressIndicator(strokeWidth: 2),
    );
    return Card(
      key: const Key('agent-card'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(Space.lg),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.miscellaneous_services_outlined, color: colors.primary),
            const SizedBox(width: Space.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l10n.agentTitle, style: theme.textTheme.titleMedium),
                  const SizedBox(height: Space.xs),
                  Row(
                    children: [
                      Icon(icon, size: 18, color: color),
                      const SizedBox(width: Space.iconGap),
                      Flexible(
                        child: Text(
                          state,
                          key: const Key('agent-state'),
                          style: theme.textTheme.bodyLarge,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: Space.xs),
                  Text(
                    l10n.agentExplain(os),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: Space.md),
                  Wrap(
                    spacing: Space.sm,
                    runSpacing: Space.sm,
                    children: [
                      if (agent.state != AgentRunState.running)
                        FilledButton.icon(
                          key: const Key('agent-install'),
                          onPressed: canInstall ? onInstall : null,
                          icon: busy
                              ? spinner
                              : Icon(
                                  installed ? Icons.play_arrow : Icons.download,
                                ),
                          label: Text(
                            installed ? l10n.agentReinstall : l10n.agentInstall,
                          ),
                        ),
                      if (installed)
                        OutlinedButton.icon(
                          key: const Key('agent-remove'),
                          onPressed: busy ? null : onRemove,
                          icon: busy && agent.state == AgentRunState.running
                              ? spinner
                              : const Icon(Icons.delete_outline),
                          label: Text(l10n.agentRemove),
                        ),
                    ],
                  ),
                  if (!agent.bundled && !installed) ...[
                    const SizedBox(height: Space.sm),
                    Text(
                      l10n.agentNotBundled,
                      key: const Key('agent-not-bundled'),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                  if (message case final text?) ...[
                    const SizedBox(height: Space.sm),
                    Text(
                      text,
                      key: const Key('agent-message'),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.error,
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
      padding: const EdgeInsets.symmetric(vertical: Space.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color),
          const SizedBox(width: Space.md),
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
  CapabilityFeature.temperatures => l10n.capTemperatures,
  CapabilityFeature.fans => l10n.capFans,
  CapabilityFeature.cpuClock => l10n.capCpuClock,
  CapabilityFeature.battery => l10n.capBattery,
  CapabilityFeature.endOtherProcesses => l10n.capEndOtherProcesses,
  CapabilityFeature.servicesView => l10n.capServicesView,
  CapabilityFeature.servicesControl => l10n.capServicesControl,
  CapabilityFeature.startupChange => l10n.capStartupChange,
  CapabilityFeature.storageScan => l10n.capStorageScan,
  CapabilityFeature.storageFast => l10n.capStorageFast,
  CapabilityFeature.fileLevelIo => l10n.capFileLevelIo,
  CapabilityFeature.bandwidthPerProcess => l10n.capBandwidthPerProcess,
  CapabilityFeature.backgroundHistory => l10n.capBackgroundHistory,
  CapabilityFeature.fileChangesAnytime => l10n.capFileChangesAnytime,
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
      CapabilityReason.serviceStopped => l10n.capReasonServiceStopped,
      CapabilityReason.planned => l10n.capReasonPlanned,
      CapabilityReason.noSensors => l10n.capReasonNoSensors,
      CapabilityReason.noBattery => l10n.capReasonNoBattery,
      CapabilityReason.needsElevatedService =>
        l10n.capReasonNeedsElevatedService,
      CapabilityReason.driverFreeOnly => l10n.capReasonDriverFreeOnly,
      CapabilityReason.adminOrService => l10n.capReasonAdminOrService,
      CapabilityReason.tcpOnly => l10n.capReasonTcpOnly,
      CapabilityReason.ownProcessesTcpOnly => l10n.capReasonOwnProcessesTcpOnly,
      CapabilityReason.needsDriver => l10n.capReasonNeedsDriver,
      CapabilityReason.gpuFansOnly => l10n.capReasonGpuFansOnly,
    };
