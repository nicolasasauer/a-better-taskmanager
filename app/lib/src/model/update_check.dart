import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'app_settings.dart';

/// A published release: its tag (e.g. `v1.4.0`), the page it can be
/// downloaded from, and what changed.
@immutable
class Release {
  const Release({required this.tag, required this.url, this.notes = ''});

  final String tag;
  final String url;

  /// The release notes as written on GitHub (Markdown).
  final String notes;

  /// The version without the leading `v`, e.g. `1.4.0`.
  String get version => tag.startsWith(RegExp('[vV]')) ? tag.substring(1) : tag;

  Map<String, String> toJson() => {'tag': tag, 'url': url, 'notes': notes};

  /// The release stored with [toJson], or `null` if [json] isn't one.
  static Release? fromJson(Object? json) {
    if (json is! Map) return null;
    final tag = json['tag'], url = json['url'], notes = json['notes'];
    if (tag is! String || url is! String || tag.isEmpty) return null;
    if (!isReleaseUrl(url)) return null;
    return Release(tag: tag, url: url, notes: notes is String ? notes : '');
  }

  @override
  bool operator ==(Object other) =>
      other is Release &&
      other.tag == tag &&
      other.url == url &&
      other.notes == notes;

  @override
  int get hashCode => Object.hash(tag, url, notes);
}

/// Only release pages on GitHub are ever opened from the notice, whatever
/// an answer or a stored value says.
bool isReleaseUrl(String url) {
  final uri = Uri.tryParse(url);
  return uri != null && uri.scheme == 'https' && uri.host == 'github.com';
}

/// Compares two versions like `1.4.0` and `v1.10.2` number by number; a
/// missing number counts as 0 and anything after `-` or `+` is ignored.
/// Returns `null` if either isn't a version.
int? compareVersions(String a, String b) {
  List<int>? parse(String v) {
    var s = v.trim();
    if (s.startsWith(RegExp('[vV]'))) s = s.substring(1);
    s = s.split(RegExp('[-+]')).first;
    final parts = s.split('.');
    final numbers = [for (final p in parts) int.tryParse(p)];
    if (numbers.isEmpty || numbers.any((n) => n == null || n < 0)) {
      return null;
    }
    return numbers.cast<int>();
  }

  final x = parse(a), y = parse(b);
  if (x == null || y == null) return null;
  for (var i = 0; i < x.length || i < y.length; i++) {
    final d = (i < x.length ? x[i] : 0) - (i < y.length ? y[i] : 0);
    if (d != 0) return d.sign;
  }
  return 0;
}

/// Where the newest release is looked up.
abstract interface class ReleaseSource {
  /// The newest published release (not a draft or pre-release); throws if
  /// it can't be found out.
  Future<Release> latest();
}

/// Asks GitHub for the newest release of [repository] (`owner/name`). A
/// renamed repository keeps working: GitHub redirects the old name.
class GitHubReleaseSource implements ReleaseSource {
  const GitHubReleaseSource(
    this.repository, {
    this.timeout = const Duration(seconds: 15),
  });

  final String repository;
  final Duration timeout;

  @override
  Future<Release> latest() async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final request = await client
          .getUrl(
            Uri.https('api.github.com', '/repos/$repository/releases/latest'),
          )
          .timeout(timeout);
      request.headers
        ..set(HttpHeaders.acceptHeader, 'application/vnd.github+json')
        // GitHub refuses requests without one; it names no one.
        ..set(HttpHeaders.userAgentHeader, 'update-check');
      final response = await request.close().timeout(timeout);
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(timeout);
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('GitHub answered ${response.statusCode}');
      }
      return parseGitHubRelease(jsonDecode(body));
    } finally {
      client.close(force: true);
    }
  }
}

/// The release in GitHub's answer for `releases/latest`.
@visibleForTesting
Release parseGitHubRelease(Object? json) {
  if (json is! Map) throw const FormatException('not a release');
  final tag = json['tag_name'], url = json['html_url'], body = json['body'];
  if (tag is! String || tag.isEmpty || url is! String || !isReleaseUrl(url)) {
    throw const FormatException('not a release');
  }
  return Release(tag: tag, url: url, notes: body is String ? body : '');
}

/// Whether this copy was installed from the Microsoft Store, which updates
/// it by itself. App packages are installed below a `WindowsApps` folder;
/// the package from GitHub is meant for the Store (it isn't signed), so
/// people who install by hand use the zip.
bool isStoreInstall({bool? windows, String? executable}) {
  if (!(windows ?? Platform.isWindows)) return false;
  final path = executable ?? Platform.resolvedExecutable;
  return path
      .split(RegExp(r'[\\/]'))
      .any((part) => part.toLowerCase() == 'windowsapps');
}

/// Looks for a newer release at most once a day and remembers what it
/// found, so the notice stays until the user updates or skips that
/// version. Nothing is downloaded: the notice links to the release page.
class UpdateChecker extends ChangeNotifier {
  UpdateChecker({
    required this.settings,
    required this.source,
    required this.currentVersion,
    this.supported = true,
    int Function()? clockMs,
  }) : _clockMs = clockMs ?? (() => DateTime.now().millisecondsSinceEpoch) {
    settings.addListener(_onSettings);
    _enabled = settings.updateCheck;
  }

  /// How often GitHub is asked at most.
  static const interval = Duration(days: 1);

  final AppSettings settings;
  final ReleaseSource source;

  /// The version of this build, e.g. `1.3.0`.
  final Future<String> Function() currentVersion;

  /// `false` where something else updates the app (the Store) or in a
  /// development build: then nothing is checked and no setting shown.
  final bool supported;
  final int Function() _clockMs;

  late bool _enabled;
  bool _checking = false;
  String? _current;

  /// The newer release to point out, or `null`.
  Release? get available {
    if (!supported || !settings.updateCheck) return null;
    final latest = settings.updateLatest;
    final current = _current;
    if (latest == null || current == null) return null;
    if (latest.tag == settings.updateSkipped) return null;
    return (compareVersions(latest.tag, current) ?? 0) > 0 ? latest : null;
  }

  /// The version of this build, once known.
  String? get current => _current;

  /// Asks for the newest release unless that was done less than
  /// [interval] ago (or checking is off). Failures are quiet: the next
  /// start tries again.
  Future<void> checkIfDue() async {
    if (!supported || _checking) return;
    _checking = true;
    try {
      _current ??= await currentVersion();
      notifyListeners();
      if (!settings.updateCheck) return;
      final now = _clockMs();
      final last = settings.updateCheckedAtMs;
      if (last != null && now >= last && now - last < interval.inMilliseconds) {
        return;
      }
      final latest = await source.latest();
      settings
        ..updateCheckedAtMs = now
        ..updateLatest = latest;
      notifyListeners();
    } catch (e) {
      debugPrint('Update check: $e');
    } finally {
      _checking = false;
    }
  }

  /// Hides the notice for [release]; a later one is shown again.
  void skip(Release release) {
    settings.updateSkipped = release.tag;
    notifyListeners();
  }

  void _onSettings() {
    final enabled = settings.updateCheck;
    if (enabled == _enabled) return;
    _enabled = enabled;
    notifyListeners();
    if (enabled) unawaited(checkIfDue());
  }

  @override
  void dispose() {
    settings.removeListener(_onSettings);
    super.dispose();
  }
}

/// The release notes as plain lines: headings and list marks of the
/// Markdown become text, links show their words, and contributor
/// handles and pull request links that GitHub adds are dropped.
String plainReleaseNotes(String markdown) {
  final lines = <String>[];
  for (var line in const LineSplitter().convert(markdown)) {
    line = line.trimRight();
    // "Full Changelog: …compare/…" only links two tags.
    if (line.contains('**Full Changelog**')) continue;
    line = line
        .replaceAllMapped(RegExp(r'\[([^\]]*)\]\([^)]*\)'), (m) => m[1]!)
        .replaceAll(RegExp(r' by @[\w-]+( in https://\S+)?$'), '')
        .replaceAll(RegExp(r'\*\*|__|`'), '');
    final heading = RegExp(r'^#+\s*').firstMatch(line);
    if (heading != null) line = line.substring(heading.end);
    final bullet = RegExp(r'^(\s*)[*-]\s+').firstMatch(line);
    if (bullet != null) {
      line = '${bullet[1]}• ${line.substring(bullet.end)}';
    }
    if (line.trim().isEmpty && (lines.isEmpty || lines.last.isEmpty)) {
      continue;
    }
    lines.add(line.trim().isEmpty ? '' : line);
  }
  while (lines.isNotEmpty && lines.last.isEmpty) {
    lines.removeLast();
  }
  return lines.join('\n');
}
