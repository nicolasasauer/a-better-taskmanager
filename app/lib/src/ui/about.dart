import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../l10n/generated/app_localizations.dart';
import '../model/process_actions.dart';

/// Where the source code lives.
const repositoryUrl = 'https://github.com/nicolasasauer/a-better-taskmanager';

/// Shows name, version, licence and a link to the source code; the
/// standard dialog also lists the licences of all packages used.
Future<void> showAbout(
  BuildContext context, {
  required ProcessActions actions,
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
      const SizedBox(height: 16),
      Text(l10n.aboutDescription),
      const SizedBox(height: 8),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          key: const Key('about-source'),
          icon: const Icon(Icons.code),
          label: Text(l10n.aboutSource),
          onPressed: () => actions.openUrl(repositoryUrl),
        ),
      ),
    ],
  );
}
