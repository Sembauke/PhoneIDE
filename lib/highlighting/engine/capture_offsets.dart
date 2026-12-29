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

/// Finds where each participating capture group in [match] starts and ends.
///
/// Searching for a group's text within its parent's span (see [parentOf], from
/// [computeGroupParents]), after its earlier siblings, is enough when it is
/// there only once. When it isn't, as for the `]` that closes `[a[].b]`, the
/// pattern is matched once more in a form that tells.
Map<int, GroupSpan> resolveGroupOffsets(RegExpMatch match, Map<int, int> parentOf) {
  final input = match.input;
  final result = <int, GroupSpan>{0: GroupSpan(match.start, match.end)};
  // How far each group's children have been found.
  final cursors = <int, int>{0: match.start};

  // A group always has a higher number than its parent and earlier siblings.
  for (var group = 1; group <= parentOf.length; group++) {
    final text = match.group(group);
    final parent = parentOf[group]!;
    final within = result[parent];
    if (text == null || within == null) continue;
    final cursor = cursors[parent]!;
    var start = cursor;
    if (text.isNotEmpty) {
      start = input.indexOf(text, cursor);
      if (start == -1 || start + text.length > within.end) continue;
      final another = input.indexOf(text, start + 1);
      if (another != -1 && another + text.length <= within.end) {
        return _locateGroups(match, parentOf.length) ?? result;
      }
    }
    final end = start + text.length;
    result[group] = GroupSpan(start, end);
    cursors[parent] = end;
    cursors[group] = start;
  }
  return result;
}

final _locating = Expando<RegExp>();

/// Matches again with a pattern in which every group also captures all of the
/// text that follows its start, so that its length tells where that is.
Map<int, GroupSpan>? _locateGroups(RegExpMatch match, int groups) {
  final pattern = match.pattern;
  final locating = _locating[pattern] ??= RegExp(
    _addPositions(pattern.pattern),
    caseSensitive: pattern.isCaseSensitive,
    unicode: pattern.isUnicode,
  );
  final input = match.input;
  final again = locating.matchAsPrefix(input, match.start);
  if (again == null) return null;
  final result = <int, GroupSpan>{0: GroupSpan(match.start, match.end)};
  for (var group = 1; group <= groups; group++) {
    final text = again.group(group * 2 - 1);
    final rest = again.group(group * 2);
    if (text == null || rest == null) continue;
    final start = input.length - rest.length;
    if (start < match.start || start + text.length > match.end) continue;
    result[group] = GroupSpan(start, start + text.length);
  }
  return result;
}

/// Turns every capturing group `(x|y)` into `((?=([^]*))(?:x|y))`, so that
/// group n becomes group 2n-1, followed by one that holds the rest of the text.
String _addPositions(String pattern) {
  final out = StringBuffer();
  // For every open bracket, whether it is a capturing group's.
  final capturing = <bool>[];
  var inClass = false;
  for (var i = 0; i < pattern.length; i++) {
    final char = pattern[i];
    if (char == '\\' && i + 1 < pattern.length) {
      final reference =
          inClass ? null : _backreference.matchAsPrefix(pattern, i);
      if (reference != null) {
        out.write('(?:\\${int.parse(reference[1]!) * 2 - 1})');
        i += reference[0]!.length - 1;
      } else {
        out.write(char);
        out.write(pattern[++i]);
      }
      continue;
    }
    out.write(char);
    if (inClass) {
      if (char == ']') inClass = false;
    } else if (char == '[') {
      inClass = true;
    } else if (char == '(') {
      final name = _groupName.matchAsPrefix(pattern, i);
      if (name != null) {
        out.write(name[0]!.substring(1));
        i += name[0]!.length - 1;
      }
      capturing.add(name != null || !pattern.startsWith('?', i + 1));
      if (capturing.last) out.write('(?=([^]*))(?:');
    } else if (char == ')' &&
        capturing.isNotEmpty &&
        capturing.removeLast()) {
      out.write(')');
    }
  }
  return out.toString();
}

final _backreference = RegExp(r'\\([1-9][0-9]*)');
final _groupName = RegExp(r'\(\?<[A-Za-z_]\w*>');
