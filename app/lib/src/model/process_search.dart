import 'dart:async';

import 'package:flutter/foundation.dart';

import '../rust/api/monitor.dart';
import '../rust/api/process_details.dart' as rust;
import 'fuzzy_match.dart';

/// Where a process matched a search, for highlighting.
class ProcessMatch {
  const ProcessMatch({
    this.name = const [],
    this.path = const [],
    this.commandLine = const [],
    this.publisher = const [],
    this.pid = false,
    this.allInName = true,
  });

  final List<MatchRange> name;
  final List<MatchRange> path;
  final List<MatchRange> commandLine;
  final List<MatchRange> publisher;

  /// A word was the process ID.
  final bool pid;

  /// Every word matched the name, so nothing else needs to be shown to
  /// explain the match.
  final bool allInName;
}

/// What the search knows about a process beyond the process list.
class SearchDetails {
  const SearchDetails({this.commandLine = '', this.publisher});

  /// Program and arguments; empty if unknown.
  final String commandLine;
  final String? publisher;
}

/// A search over the process list: every word of the query has to match
/// the name, the program path, the command line, the publisher or the PID.
///
/// Name and publisher match fuzzily (word starts, typos; see
/// [fuzzyMatchWord]); path and command line only as plain substrings, as
/// they are long enough to contain almost anything otherwise. Matching
/// filters the list but never reorders it, so rows don't jump while typing.
class ProcessSearch {
  ProcessSearch(String query, {this.details}) : words = queryWords(query);

  /// No filter.
  static final empty = ProcessSearch('');

  final List<String> words;

  /// Command line and publisher of a process, where known.
  final SearchDetails? Function(ProcessSample p)? details;

  bool get isEmpty => words.isEmpty;

  /// Whether [p] matches.
  bool matches(ProcessSample p) => isEmpty || match(p) != null;

  /// Where [p] matches, or `null` if it doesn't.
  ProcessMatch? match(ProcessSample p) {
    if (isEmpty) return const ProcessMatch();
    final extra = details?.call(p);
    final name = <MatchRange>[];
    final path = <MatchRange>[];
    final commandLine = <MatchRange>[];
    final publisher = <MatchRange>[];
    var pid = false;
    var allInName = true;
    final pidText = '${p.pid}';
    for (final word in words) {
      var found = false;
      bool add(List<MatchRange> into, String? text, FuzzyLevel level) {
        if (text == null || text.isEmpty) return false;
        final m = fuzzyMatchWord(word, text, level: level);
        if (m == null) return false;
        into.addAll(m.ranges);
        return true;
      }

      if (word == pidText) {
        pid = true;
        found = true;
      }
      // Each field is tried, so all places a word appears are highlighted.
      final inName = add(name, p.name, FuzzyLevel.full);
      if (!inName && word != pidText) allInName = false;
      found = inName | found;
      found = add(publisher, extra?.publisher, FuzzyLevel.full) | found;
      found = add(path, p.exePath, FuzzyLevel.substring) | found;
      found =
          add(commandLine, extra?.commandLine, FuzzyLevel.substring) | found;
      if (!found) return null;
    }
    return ProcessMatch(
      name: mergeRanges(name),
      path: mergeRanges(path),
      commandLine: mergeRanges(commandLine),
      publisher: mergeRanges(publisher),
      pid: pid,
      allInName: allInName,
    );
  }

  /// The ranges of [label] matched by the query (the label of a group row,
  /// for highlighting).
  List<MatchRange> rangesIn(String label) => mergeRanges([
    for (final w in words) ...?fuzzyMatchWord(w, label)?.ranges,
  ]);
}

/// Reads command lines and publishers, for processes not known yet.
typedef SearchDetailsReader = Future<Map<String, SearchDetails>> Function(
  List<ProcessSample> processes,
);

/// Command line and publisher of the running processes, read once per
/// process and only while a search is active (reading them for every
/// process on every tick would cost too much).
class ProcessSearchDetails extends ChangeNotifier {
  ProcessSearchDetails({SearchDetailsReader? read})
    : _read = read ?? _readFromSystem;

  final SearchDetailsReader _read;
  final Map<String, SearchDetails> _known = {};

  /// Processes asked about, found or not, so they aren't asked again.
  final Set<String> _asked = {};
  bool _busy = false;
  bool _disposed = false;

  /// Key of a process: a reused PID is a different process.
  static String keyOf(ProcessSample p) => '${p.pid}:${p.startTimeS}';

  /// What is known about [p].
  SearchDetails? of(ProcessSample p) => _known[keyOf(p)];

  /// Reads what is missing for [processes] (one read at a time); listeners
  /// are told when something new is known. Forgets ended processes.
  Future<void> update(List<ProcessSample> processes) async {
    if (_busy || _disposed) return;
    final alive = {for (final p in processes) keyOf(p)};
    _known.removeWhere((k, _) => !alive.contains(k));
    _asked.removeWhere((k) => !alive.contains(k));
    final missing = [
      for (final p in processes)
        if (!_asked.contains(keyOf(p))) p,
    ];
    if (missing.isEmpty) return;
    _busy = true;
    try {
      final found = await _read(missing);
      if (_disposed) return;
      _asked.addAll(missing.map(keyOf));
      _known.addAll(found);
      if (found.isNotEmpty) notifyListeners();
    } catch (e) {
      // Not essential: the search still covers name, path and PID.
      _asked.addAll(missing.map(keyOf));
      debugPrint('process search details: $e');
    } finally {
      _busy = false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  static Future<Map<String, SearchDetails>> _readFromSystem(
    List<ProcessSample> processes,
  ) async {
    final infos = await rust.processSearchInfo(
      processes: [
        for (final p in processes)
          rust.ProcessKey(pid: p.pid, startTimeS: p.startTimeS),
      ],
    );
    return {
      for (final i in infos)
        '${i.pid}:${i.startTimeS}': SearchDetails(
          commandLine: i.commandLine,
          publisher: i.publisher,
        ),
    };
  }
}
