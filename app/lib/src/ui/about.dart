import 'dart:io' show pid;

import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../l10n/generated/app_localizations.dart';
import '../model/history.dart';
import '../model/monitor_controller.dart';
import '../model/own_process.dart';
import '../model/process_actions.dart';
import '../util/format.dart';
import 'design.dart';

/// Where the source code lives.
const repositoryUrl = 'https://github.com/nicolasasauer/a-better-taskmanager';

/// Shows name, version, licence and a link to the source code; the
/// standard dialog also lists the licences of all packages used.
Future<void> showAbout(
  BuildContext context, {
  required ProcessActions actions,
  MonitorController? controller,
  HistoryService? history,
  Future<PackageInfo> Function() packageInfo = PackageInfo.fromPlatform,
}) async {
  final info = await packageInfo();
  if (!context.mounted) return;
  final l10n = AppLocalizations.of(context);
  final build = info.buildNumber;
  showAboutDialog(
    context: context,
    applicationName: l10n.appTitle,
    applicationVersion: build.isEmpty || build == '0'
        ? l10n.aboutVersion(info.version)
        : l10n.aboutVersionBuild(info.version, build),
    applicationIcon: Image.asset(
      'assets/icon/app_icon.png',
      width: 48,
      height: 48,
      excludeFromSemantics: true,
    ),
    applicationLegalese: l10n.aboutLicense,
    children: [
      const SizedBox(height: Space.lg),
      Text(l10n.aboutDescription),
      const SizedBox(height: Space.sm),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          key: const Key('about-source'),
          icon: const Icon(Icons.code),
          label: Text(l10n.aboutSource),
          onPressed: () => actions.openUrl(repositoryUrl),
        ),
      ),
      if (controller != null) ...[
        const SizedBox(height: Space.lg),
        FootprintSection(controller: controller, history: history),
      ],
    ],
  );
}

/// What GlassTask itself costs on this computer: the app and, if it runs,
/// the background service, averaged over the process history, plus the
/// history it keeps on disk.
class FootprintSection extends StatefulWidget {
  const FootprintSection({super.key, required this.controller, this.history});

  final MonitorController controller;
  final HistoryService? history;

  @override
  State<FootprintSection> createState() => _FootprintSectionState();
}

class _FootprintSectionState extends State<FootprintSection> {
  int? _stored;

  @override
  void initState() {
    super.initState();
    final history = widget.history;
    if (history != null && history.error == null) {
      history.sizeBytes().then((size) {
        if (mounted) setState(() => _stored = size);
      }, onError: (Object _) {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return ValueListenableBuilder(
      valueListenable: widget.controller.processes,
      builder: (context, processes, _) {
        final history = widget.controller.processHistory;
        final app = footprintOf(history, pid);
        final agentPid = processes
            ?.where((p) => agentProgramNames.contains(p.name))
            .firstOrNull
            ?.pid;
        final agent = agentPid == null ? null : footprintOf(history, agentPid);
        String line(Footprint f) => l10n.footprintLine(
          formatPercentPrecise(f.cpuPercent, locale),
          formatBytes(f.memoryBytes, locale),
          formatBytes(f.diskBytesPerSec.round(), locale),
        );
        final span = app?.span ?? agent?.span;
        final stored = _stored;
        return Column(
          key: const Key('about-footprint'),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.footprintTitle, style: theme.textTheme.titleSmall),
            const SizedBox(height: Space.iconGap),
            _row(
              context,
              l10n.footprintApp,
              app == null ? l10n.footprintMeasuring : line(app),
              const Key('footprint-app'),
            ),
            if (agent != null)
              _row(
                context,
                l10n.footprintAgent,
                line(agent),
                const Key('footprint-agent'),
              ),
            if (stored != null)
              _row(
                context,
                l10n.footprintStored,
                formatBytes(stored, locale),
                const Key('footprint-stored'),
              ),
            if (span != null && span.inSeconds > 0) ...[
              const SizedBox(height: Space.xs),
              Text(
                l10n.footprintNote((span.inSeconds / 60).ceil()),
                style: muted,
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _row(BuildContext context, String label, String value, Key key) =>
      Padding(
        key: key,
        padding: const EdgeInsets.symmetric(vertical: Space.xxs),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 150, child: Text(label)),
            Expanded(child: Text(value)),
          ],
        ),
      );
}
