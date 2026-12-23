/// Dart's [RegExpMatch] gives the text each capture group matched
/// ([Match.group]) but, unlike most regex APIs, no way to ask where within
/// the match that group started or ended. TextMate `captures` need exactly
/// that (to scope the right sub-range of a match), so this reconstructs it:
/// [computeGroupParents] reads a pattern's source once, at compile time, to
/// learn which group is nested inside which; [resolveGroupOffsets] then
/// uses that shape, at match time, to place each participating group within
/// the matched text by searching for its captured text in the right place
/// rather than blindly from position zero (which breaks as soon as a
/// sibling group's text repeats elsewhere in the match).
library;

/// Maps each capturing group's index to its nearest enclosing capturing
/// group's index, or `0` (the whole match) if it isn't nested in another
/// group. Non-capturing groups (`(?:`), lookaround (`(?=`, `(?!`, `(?<=`,
/// `(?<!`) and comments (`(?#`) don't get an index of their own, but a
/// group nested inside one still resolves to its nearest *capturing*
/// ancestor.
Map<int, int> computeGroupParents(String pattern) {
  final parents = <int, int>{};
  // stack[i] is the nearest enclosing capturing group's index (0 = root)
  // at the current nesting depth.
  final stack = <int>[0];
  var nextIndex = 1;
  var i = 0;
  var inClass = false;

  while (i < pattern.length) {
    final char = pattern[i];
    if (char == '\\') {
      i += 2;
      continue;
    }
    if (inClass) {
      if (char == ']') inClass = false;
      i++;
      continue;
    }
    if (char == '[') {
      inClass = true;
      i++;
      continue;
    }
    if (char == '(') {
      if (pattern.startsWith('(?<', i) &&
          !pattern.startsWith('(?<=', i) &&
          !pattern.startsWith('(?<!', i)) {
        // Named capturing group: (?<name>...).
        final index = nextIndex++;
        parents[index] = stack.last;
        stack.add(index);
        i += 2;
        continue;
      }
      if (pattern.startsWith('(?P<', i)) {
        // Python-style named capturing group: (?P<name>...).
        final index = nextIndex++;
        parents[index] = stack.last;
        stack.add(index);
        i += 2;
        continue;
      }
      if (pattern.startsWith('(?', i)) {
        // Non-capturing: (?:, (?=, (?!, (?<=, (?<!, (?#, or anything else
        // introduced by `(?` this engine doesn't specifically recognize.
        // Propagate the current capturing ancestor unchanged.
        stack.add(stack.last);
        i += 2;
        continue;
      }
      final index = nextIndex++;
      parents[index] = stack.last;
      stack.add(index);
      i++;
      continue;
    }
    if (char == ')') {
      if (stack.length > 1) stack.removeLast();
      i++;
      continue;
    }
    i++;
  }

  return parents;
}

class GroupSpan {
  const GroupSpan(this.start, this.end);
  final int start;
  final int end;
}

/// Finds where each participating capture group in [match] starts and
/// ends, using [parentOf] (from [computeGroupParents], computed once for
/// the pattern that produced [match]) to search each group's captured text
/// only within its parent's own span, in document order among siblings.
/// This resolves correctly even when two sibling groups capture identical
/// text, as long as the grammar doesn't nest a group inside another that
/// opens later in the pattern but matches earlier in the input (not
/// possible for a regex's own capture groups).
Map<int, GroupSpan> resolveGroupOffsets(Match match, Map<int, int> parentOf) {
  final childrenOf = <int, List<int>>{};
  for (final entry in parentOf.entries) {
    childrenOf.putIfAbsent(entry.value, () => []).add(entry.key);
  }
  for (final children in childrenOf.values) {
    children.sort();
  }

  final input = match.input;
  final result = <int, GroupSpan>{};

  void resolve(int groupIndex, int rangeStart, int rangeEnd) {
    var cursor = rangeStart;
    for (final child in childrenOf[groupIndex] ?? const <int>[]) {
      final text = match.group(child);
      if (text == null) continue;
      if (text.isEmpty) {
        result[child] = GroupSpan(cursor, cursor);
        continue;
      }
      final foundStart = input.indexOf(text, cursor);
      if (foundStart == -1 || foundStart + text.length > rangeEnd) continue;
      final foundEnd = foundStart + text.length;
      result[child] = GroupSpan(foundStart, foundEnd);
      resolve(child, foundStart, foundEnd);
      cursor = foundEnd;
    }
  }

  resolve(0, match.start, match.end);
  return result;
}
