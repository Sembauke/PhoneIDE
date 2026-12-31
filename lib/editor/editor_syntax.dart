part of 'editor.dart';

// Basic block-opening detection for Enter outside Python. Scan once, retaining
// quote/comment state between rows; indices are zero-based.
Set<int> _blockOpeningLines(String text, String language) {
  if (!const {'javascript', 'js', 'css', 'json'}
      .contains(language.toLowerCase())) {
    return const {};
  }

  final openings = <int>{};
  final line = StringBuffer();
  var row = 0;
  var quote = '';
  var escaped = false;
  var lineComment = false;
  var blockComment = false;

  void recordLine() {
    if (quote.isNotEmpty || blockComment) return;
    final code = line.toString().trim();
    if (code.endsWith('{') || code.endsWith('[') || code.endsWith('(')) {
      openings.add(row);
    }
  }

  for (var index = 0; index < text.length; index++) {
    final character = text[index];
    if (character == '\n') {
      recordLine();
      line.clear();
      row++;
      lineComment = false;
      if (quote != '`' && !escaped) quote = '';
      escaped = false;
      continue;
    }
    if (lineComment) continue;
    if (blockComment) {
      if (text.startsWith('*/', index)) {
        blockComment = false;
        index++;
      }
      continue;
    }
    if (quote.isNotEmpty) {
      if (escaped) {
        escaped = false;
      } else if (character == '\\') {
        escaped = true;
      } else if (character == quote) {
        quote = '';
      }
      continue;
    }
    if (text.startsWith('//', index)) {
      lineComment = true;
    } else if (text.startsWith('/*', index)) {
      blockComment = true;
      index++;
      line.write(' ');
    } else if (character == '"' || character == "'" || character == '`') {
      quote = character;
      line.write(' ');
    } else {
      line.write(character);
    }
  }
  recordLine();
  return openings;
}
