import 'package:a_better_taskmanager/src/model/fuzzy_match.dart';
import 'package:a_better_taskmanager/src/model/process_search.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

/// The matched parts of [text], e.g. `['Vis', 'Stu']`.
List<String>? parts(String word, String text, {FuzzyLevel? level}) {
  final m = level == null
      ? fuzzyMatchWord(word, text)
      : fuzzyMatchWord(word, text, level: level);
  return m == null
      ? null
      : [for (final (a, b) in m.ranges) text.substring(a, b)];
}

void main() {
  group('fuzzyMatchWord', () {
    test('finds substrings, ignoring case', () {
      expect(parts('CHRO', 'chrome'), ['chro']);
      expect(parts('ome', 'Chrome'), ['ome']);
      expect(parts('', 'x'), isEmpty);
    });

    test('finds the starts of words, as initials or pieces', () {
      expect(parts('vsc', 'Visual Studio Code'), ['V', 'S', 'C']);
      expect(parts('visstu', 'Visual Studio Code'), ['Vis', 'Stu']);
      expect(parts('winexp', 'Windows Explorer'), ['Win', 'Exp']);
      // camelCase and digits start words too.
      expect(parts('msed', 'MsMpEng-Edge'), ['Ms', 'Ed']);
      expect(parts('sh', 'SearchHost'), ['S', 'H']);
    });

    test('does not scatter letters across a word', () {
      // "c", "d" inside words are no word starts.
      expect(parts('cd', 'abcd efgh'), ['cd']); // substring
      expect(parts('ce', 'abc def'), isNull);
    });

    test('tolerates a typo in words of five letters or more', () {
      expect(parts('crhome', 'chrome'), ['chrome']); // swapped letters
      expect(parts('chorme', 'Google Chrome'), ['Chrome']);
      expect(parts('firefx', 'firefox'), isNotNull); // a missing letter
      expect(parts('explorr', 'explorer.exe'), isNotNull);
      expect(parts('spotifi', 'Spotify'), ['Spotify']); // a wrong letter
      // Two for long words.
      expect(parts('thunderbrid', 'thunderbird'), isNotNull);
      expect(parts('thndrbird', 'thunderbird'), isNotNull);
    });

    test('short words need to match exactly', () {
      expect(parts('cdoe', 'code'), isNull);
      expect(parts('nothing', 'systemd'), isNull);
    });

    test('a substring beats word starts, which beat a typo', () {
      final exact = fuzzyMatchWord('code', 'code')!.score;
      final initials = fuzzyMatchWord('vsc', 'Visual Studio Code')!.score;
      final typo = fuzzyMatchWord('crhome', 'chrome')!.score;
      expect(exact, greaterThan(initials));
      expect(initials, greaterThan(typo));
    });

    test('substring level matches nothing looser', () {
      expect(parts('crhome', 'chrome', level: FuzzyLevel.substring), isNull);
      expect(
        parts('vsc', 'Visual Studio Code', level: FuzzyLevel.substring),
        isNull,
      );
      expect(parts('udio', 'Studio', level: FuzzyLevel.substring), ['udio']);
    });
  });

  test('mergeRanges joins overlapping ranges', () {
    expect(mergeRanges([(5, 7), (0, 2), (1, 3), (7, 9)]), [(0, 3), (5, 9)]);
  });

  test('queryWords splits at white space', () {
    expect(queryWords('  vis   stu '), ['vis', 'stu']);
    expect(queryWords(' '), isEmpty);
  });

  group('ProcessSearch', () {
    final code = process(
      42,
      'Code',
      exe: r'C:\Program Files\Microsoft VS Code\Code.exe',
    );
    final node = process(7, 'node', exe: '/usr/bin/node');
    SearchDetails? details(p) => switch (p.pid) {
      42 => const SearchDetails(
        commandLine: 'Code.exe --type=renderer --lang=de',
        publisher: 'Microsoft Corporation',
      ),
      7 => const SearchDetails(commandLine: 'node server.js --port 8080'),
      _ => null,
    };
    ProcessSearch search(String q) => ProcessSearch(q, details: details);

    test('every word has to match somewhere', () {
      expect(search('code micro').matches(code), isTrue);
      expect(search('code node').matches(code), isFalse);
    });

    test('matches publisher and command line, and says where', () {
      final byPublisher = search('micrsoft').match(code)!; // with a typo
      expect(byPublisher.publisher, isNotEmpty);
      expect(byPublisher.name, isEmpty);
      expect(byPublisher.allInName, isFalse);
      expect(search('code').match(code)!.allInName, isTrue);
      expect(search('cod micro').match(code)!.allInName, isFalse);

      final byArgs = search('server.js').match(node)!;
      expect(byArgs.commandLine, [(5, 14)]);
      // The command line takes plain substrings only.
      expect(search('srever.js').matches(node), isFalse);
    });

    test('matches the exact PID', () {
      expect(search('42').match(code)!.pid, isTrue);
      expect(search('4').matches(code), isFalse);
    });

    test('works without details', () {
      expect(ProcessSearch('node').matches(node), isTrue);
      expect(ProcessSearch('server').matches(node), isFalse);
      expect(ProcessSearch.empty.matches(node), isTrue);
    });

    test('highlights a group label', () {
      expect(search('cod').rangesIn('Code'), [(0, 3)]);
    });
  });

  group('ProcessSearchDetails', () {
    test('reads each process once and forgets ended ones', () async {
      final asked = <List<int>>[];
      final cache = ProcessSearchDetails(
        read: (list) async {
          asked.add([for (final p in list) p.pid]);
          return {
            for (final p in list)
              if (p.pid != 2)
                ProcessSearchDetails.keyOf(p): SearchDetails(
                  commandLine: 'cmd ${p.pid}',
                ),
          };
        },
      );
      var notified = 0;
      cache.addListener(() => notified++);
      final a = process(1, 'a');
      final b = process(2, 'b');
      await cache.update([a, b]);
      await cache.update([a, b]);
      expect(asked, [
        [1, 2],
      ]);
      expect(cache.of(a)?.commandLine, 'cmd 1');
      expect(cache.of(b), isNull);
      expect(notified, 1);

      // A reused PID is a new process.
      final a2 = process(1, 'a', start: 99);
      await cache.update([a2]);
      expect(asked.last, [1]);
      expect(cache.of(a), isNull);
      expect(cache.of(a2)?.commandLine, 'cmd 1');
    });

    test('a failed read is not retried for the same processes', () async {
      var reads = 0;
      final cache = ProcessSearchDetails(
        read: (_) async {
          reads++;
          throw StateError('no access');
        },
      );
      await cache.update([process(1, 'a')]);
      await cache.update([process(1, 'a')]);
      expect(reads, 1);
    });
  });

  test('a very long word (pasted text) only matches as a substring', () {
    // Typos and word starts for a 40-letter word find nonsense and cost
    // time on every keystroke and every refresh with thousands of rows.
    final long = 'abcdefghijklmnopqrstuvwxyzabcdefghijklmn';
    expect(fuzzyMatchWord(long, 'x$long'), isNotNull);
    final typo = long.replaceRange(20, 21, 'Z');
    expect(fuzzyMatchWord(typo, 'x$long'), isNull);
    expect(
      fuzzyMatchWord('abcdefghiZklm', 'abcdefghijklm'),
      isNotNull,
      reason: 'shorter words still allow typos',
    );
  });
}
