import 'dart:math' as math;

/// A span of matched characters, `[start, end)`.
typedef MatchRange = (int start, int end);

/// How well one search word matched a text, and where.
class FuzzyMatch {
  const FuzzyMatch(this.score, this.ranges);

  /// Higher is better: a plain substring beats word starts, which beat a
  /// match with a typo.
  final int score;

  /// The matched characters, sorted, not overlapping.
  final List<MatchRange> ranges;
}

/// How far [fuzzyMatchWord] may go.
enum FuzzyLevel {
  /// Only a plain substring (long texts such as command lines, where looser
  /// matching finds something almost everywhere).
  substring,

  /// Substring, word starts (`vsc` → **V**isual **S**tudio **C**ode) and
  /// typos (one for words of 5+ letters, two for 9+).
  full,
}

/// Longer search words (pasted text) only match as a substring: typos and
/// word starts would find nonsense, and cost time on every keystroke and
/// every refresh of thousands of rows.
const maxFuzzyWordLength = 32;

/// Matches one search [word] against [text], ignoring case.
///
/// Tried in order: a substring (`chro` in `chrome`), the starts of words in
/// order (`vis stu` per word, `vsc` as initials, `winexp` →
/// **Win**dows **Exp**lorer), and an approximate substring that allows a
/// letter to be missing, extra, wrong or swapped with its neighbour
/// (`crhome`, `chorme`, `firefx`). Returns `null` if nothing fits.
FuzzyMatch? fuzzyMatchWord(
  String word,
  String text, {
  FuzzyLevel level = FuzzyLevel.full,
}) {
  final w = word.toLowerCase();
  final t = text.toLowerCase();
  if (w.isEmpty) return const FuzzyMatch(0, []);
  // Lower-casing can change the length of some characters (e.g. 'İ');
  // ranges must stay valid for the original text then.
  final sameLength = t.length == text.length;

  final at = t.indexOf(w);
  if (at >= 0) {
    final wordStart = _isWordStart(text, at);
    return FuzzyMatch(wordStart ? 110 : 100, [(at, at + w.length)]);
  }
  if (level == FuzzyLevel.substring ||
      !sameLength ||
      w.length > maxFuzzyWordLength) {
    return null;
  }

  if (w.length >= 2) {
    final ranges = _wordStarts(w, t, text);
    if (ranges != null) return FuzzyMatch(70 - ranges.length, ranges);
  }

  final typos = w.length >= 9
      ? 2
      : w.length >= 5
      ? 1
      : 0;
  if (typos > 0) {
    final approx = _approximate(w, t, typos);
    if (approx != null) {
      final (start, end, distance) = approx;
      return FuzzyMatch(40 - 10 * distance, [(start, end)]);
    }
  }
  return null;
}

/// Whether a word starts at [i] of [text]: at the beginning, after a
/// character that is not a letter or digit, or at a capital after a small
/// letter (`camelCase`) or a digit after a letter.
bool _isWordStart(String text, int i) {
  if (i == 0) return true;
  final prev = text[i - 1];
  final c = text[i];
  if (!_isAlnum(prev)) return true;
  if (_isUpper(c) && !_isUpper(prev)) return true;
  if (_isDigit(c) && !_isDigit(prev)) return true;
  return false;
}

bool _isAlnum(String c) => c.toLowerCase() != c.toUpperCase() || _isDigit(c);
bool _isUpper(String c) => c != c.toLowerCase() && c == c.toUpperCase();
bool _isDigit(String c) {
  final u = c.codeUnitAt(0);
  return u >= 0x30 && u <= 0x39;
}

/// [w] as pieces that each begin at a word start of [t], in order; the
/// fewest pieces win. `null` if there is no such split.
List<MatchRange>? _wordStarts(String w, String t, String original) {
  final starts = [
    for (var i = 0; i < t.length; i++)
      if (_isWordStart(original, i)) i,
  ];
  if (starts.isEmpty) return null;
  // best[k][s]: fewest pieces to match w[k..] when the next piece may start
  // at word-start index s or later (memoised search).
  final memo = <int, List<MatchRange>?>{};
  List<MatchRange>? solve(int k, int fromStart) {
    if (k == w.length) return const [];
    final key = k * (starts.length + 1) + fromStart;
    if (memo.containsKey(key)) return memo[key];
    List<MatchRange>? best;
    for (var s = fromStart; s < starts.length; s++) {
      final pos = starts[s];
      // The longest piece of w from k that matches at pos, then shorter.
      var len = 0;
      while (k + len < w.length &&
          pos + len < t.length &&
          t[pos + len] == w[k + len]) {
        len++;
      }
      for (var l = len; l >= 1; l--) {
        final end = pos + l;
        var next = s + 1;
        while (next < starts.length && starts[next] < end) {
          next++;
        }
        final rest = solve(k + l, next);
        if (rest != null && (best == null || rest.length + 1 < best.length)) {
          best = [(pos, end), ...rest];
          if (best.length == 1) break;
        }
      }
      if (best != null && best.length == 1) break;
    }
    memo[key] = best;
    return best;
  }

  return solve(0, 0);
}

/// The substring of [t] closest to [w] within [maxDistance] edits (insert,
/// delete, replace, swap two neighbours): `(start, end, distance)`, or
/// `null`. Sellers' algorithm: a match may start anywhere in [t].
(int, int, int)? _approximate(String w, String t, int maxDistance) {
  final m = w.length;
  final n = t.length;
  if (n == 0) return null;
  // Rows of the edit-distance table, and where each cell's match started.
  var prev2 = List<int>.filled(n + 1, 0);
  var prev = List<int>.filled(n + 1, 0);
  var cur = List<int>.filled(n + 1, 0);
  var startPrev2 = List<int>.generate(n + 1, (j) => j);
  var startPrev = List<int>.generate(n + 1, (j) => j);
  var startCur = List<int>.filled(n + 1, 0);
  for (var i = 1; i <= m; i++) {
    cur[0] = i;
    startCur[0] = 0;
    for (var j = 1; j <= n; j++) {
      final cost = w[i - 1] == t[j - 1] ? 0 : 1;
      var best = prev[j - 1] + cost;
      var start = startPrev[j - 1];
      if (prev[j] + 1 < best) {
        best = prev[j] + 1;
        start = startPrev[j];
      }
      if (cur[j - 1] + 1 < best) {
        best = cur[j - 1] + 1;
        start = startCur[j - 1];
      }
      if (i > 1 &&
          j > 1 &&
          w[i - 1] == t[j - 2] &&
          w[i - 2] == t[j - 1] &&
          prev2[j - 2] + 1 < best) {
        best = prev2[j - 2] + 1;
        start = startPrev2[j - 2];
      }
      cur[j] = best;
      startCur[j] = start;
    }
    // Rotate the rows.
    final r = prev2;
    prev2 = prev;
    prev = cur;
    cur = r;
    final s = startPrev2;
    startPrev2 = startPrev;
    startPrev = startCur;
    startCur = s;
  }
  int? bestEnd;
  var bestDistance = maxDistance + 1;
  for (var j = 1; j <= n; j++) {
    // On a tie, a match one letter longer wins (`spotifi` → all of
    // `Spotify`, not `Spotif` with the `i` left over).
    if (prev[j] < bestDistance ||
        (prev[j] == bestDistance && bestEnd == j - 1)) {
      bestDistance = prev[j];
      bestEnd = j;
    }
  }
  if (bestEnd == null) return null;
  final start = startPrev[bestEnd];
  // A match must cover most of the word, not just a few letters of it.
  if (bestEnd - start < math.max(1, m - maxDistance)) return null;
  return (start, bestEnd, bestDistance);
}

/// Merges overlapping or touching ranges, sorted.
List<MatchRange> mergeRanges(Iterable<MatchRange> ranges) {
  final sorted = ranges.toList()..sort((a, b) => a.$1.compareTo(b.$1));
  final out = <MatchRange>[];
  for (final r in sorted) {
    if (out.isNotEmpty && r.$1 <= out.last.$2) {
      final last = out.removeLast();
      out.add((last.$1, math.max(last.$2, r.$2)));
    } else {
      out.add(r);
    }
  }
  return out;
}

/// The words of a search query (split at white space).
List<String> queryWords(String query) => [
  for (final w in query.trim().split(RegExp(r'\s+')))
    if (w.isNotEmpty) w,
];
