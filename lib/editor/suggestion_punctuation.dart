part of 'suggestions.dart';

final _beforeClass = RegExp(r'\b(?:new|instanceof|extends)\s+$');
final _pythonClass = RegExp(r'^\s*class\s|\bexcept\b|@$');
final _objectChain = RegExp(r'(?:[\w$]+\??\.)+$');

/// A function is given to one of these, and not called.
final _passesOn = RegExp(
    r'(?:\b(?:setTimeout|setInterval|map|filter|forEach|then|catch|finally'
    r'|sort|reduce|some|every|find|findIndex|requestAnimationFrame|useEffect)\('
    r'|\b(?:add|remove)EventListener\([^()]*,'
    r'|\([^()]*\b(?:key|command|target|type|default_factory|callback|func'
    r'|function|handler)\s*='
    r'|\bon(?:[A-Z]\w*|click|change|input|submit|load|focus|blur|scroll|resize'
    r'|error|message|key\w+|mouse\w+)\s*=\s*\{?'
    r'|\btypeof|\bexport(?:\s+default)?|\bexports\s*=)\s*$');

/// A class is only named after one of these.
final _pythonType = RegExp(r'(?:->\s*'
    r'|\bdef\s+\w+\s*\([^)]*:[\w\s\[\],|.]*'
    r'|^\s*(?!(?:else|try|finally)\b)[\w.]+\s*:[\w\s\[\],|.]*'
    r'|\bis\s+(?:not\s+)?'
    r'|\btype\([^()]*\)\s*[=!]=\s*'
    r'|\bis(?:instance|subclass)\([^()]*,\s*\(?[\w\s,.]*'
    r'|\b(?:list|dict|set|tuple|type|[A-Z]\w*)\[[\w\s,|\[\].]*)$');

final _pythonDefinition = RegExp(r'^\s*(?:async\s+)?def\s+$');
final _pythonProperty = RegExp(r'^\s*@(?:[\w.]*property|\w+\.setter)\b');
final _pythonSelf = RegExp(r'^\s*(?:self|cls)\s*,?');
final _javaScriptDefinition = RegExp(r'\bfunction\*?\s+$');
final _classDefinition =
    RegExp(r'^\s*(?:export\s+)?(?:default\s+)?(?:abstract\s+)?class\s+$');
final _parameterList = RegExp(r'^\s*\(([^)]*)');
final _assigned = RegExp(r'^\s*(?::[^=]*)?=(?![=>])\s*(.*)$');
final _functionValue = RegExp(
    r'^(?:async\s*)?(?:function\b[^(]*\(([^)]*)|\(([^()]*)\)\s*(?::[^=]*)?=>'
    r'|([\w$]+)\s*=>|lambda\b([^:]*):)');
final _loopStart = RegExp(r'\bfor\s*\(?\s*(?:const\s+|let\s+|var\s+)?'
    r'(?:\w+\s*,\s*)*$');
final _inParameters = RegExp(r'\bdef\s+\w+\s*\([^)]*$');
final _inCall = RegExp(r'\([^()]*$');
final _imports = RegExp(r'^\s*import\s+([^#]+)');
final _importsFrom = RegExp(r'^\s*from\s+(\w+)\s+import\s+([^#]+)');

/// What the document says about a name. The [parameters] of a function are null
/// if they can't be known.
typedef _Use = ({_Kind kind, String? parameters});

enum _Kind { unknown, called, value, function, type }

/// Adds what always comes after a word: a dot, or brackets with the cursor in
/// between. These take long to type on a phone.
extension _Punctuation on _Suggester {
  /// [found] with that, or null if there is too little to add.
  Suggestion? _withPunctuation(
      Suggestion? found, String rest, _Language language,
      {required bool isMember}) {
    if (found == null) return null;
    final (after, inside) = _punctuationOf(found.word, rest,
        isPython: language == _Language.python, isMember: isMember);
    final text = '${found.text}$after';
    return text.length < _least
        ? null
        : Suggestion(text, caret: text.length - inside, word: found.word);
  }

  /// What comes after [word], and how much of that is after the cursor.
  (String, int) _punctuationOf(String word, String rest,
      {required bool isPython, required bool isMember}) {
    final use = _useOf(word, isPython: isPython, isMember: isMember);
    // `self` is always one of the parameters.
    final isValue = use.kind == _Kind.value && word != 'self';
    if (!isValue &&
        _needsDot(word, rest, isPython: isPython, isMember: isMember)) {
      return ('.', 0);
    }
    if (!isPython && !isMember && javaScriptBlocks.contains(word)) {
      return (' ()', 1);
    }
    if (isPython && !isMember && word == 'super') return ('().', 0);
    if (!_isCalled(word, use, rest, isPython: isPython, isMember: isMember)) {
      return ('', 0);
    }
    final withoutValues =
        isPython ? pythonWithoutValues : javaScriptWithoutValues;
    final takesNothing = use.parameters?.trim().isEmpty ??
        (isMember && withoutValues.contains(word));
    return ('()', takesNothing ? 0 : 1);
  }

  /// Whether [word] is of no use without one of its members.
  bool _needsDot(String word, String rest,
      {required bool isPython, required bool isMember}) {
    if (isMember) return !isPython && javaScriptMemberObjects.contains(word);
    if (isPython) return word == 'self' || _isImportedModule(word);
    return javaScriptObjects.contains(word) ||
        javaScriptClasses.contains(word) && !_beforeClass.hasMatch(rest);
  }

  /// Whether brackets come after [word].
  bool _isCalled(String word, _Use use, String rest,
      {required bool isPython, required bool isMember}) {
    if (use.kind == _Kind.value ||
        _passesOn.hasMatch(rest.replaceFirst(_objectChain, ''))) {
      return false;
    }
    if (isMember) {
      if (use.kind == _Kind.function) return true;
      final object = _memberOf.firstMatch(rest)?[1];
      if (object == 'style') return word == 'setProperty';
      if ((isPython ? pythonProperties : javaScriptProperties).contains(word)) {
        return false;
      }
      if (use.kind == _Kind.called) return true;
      if (object == 'self' || object == 'this') return false;
      final members = isPython ? pythonMembers : javaScriptMembers;
      return (members[object] ?? members['']!).contains(word);
    }
    if (!isPython) {
      if (_beforeClass.hasMatch(rest)) return rest.trimRight().endsWith('new');
      return javaScriptFunctions.contains(word) ||
          !javaScriptWords.contains(word) &&
              (use.kind == _Kind.function || use.kind == _Kind.called);
    }
    if (_pythonClass.hasMatch(rest)) return false;
    if (word.endsWith('Error') || word == 'Exception') {
      return rest.trimRight().endsWith('raise') &&
          word != 'NotImplementedError';
    }
    if (use.kind == _Kind.type || pythonTypes.contains(word)) {
      return !_pythonType.hasMatch(rest);
    }
    return pythonFunctions.contains(word) ||
        !pythonWords.contains(word) &&
            (use.kind != _Kind.unknown || _isImportedFunction(word));
  }

  bool _isImportedModule(String word) => lines.any((line) =>
      line.contains(word) &&
      (_imports.firstMatch(line)?[1]?.split(',') ?? const []).any(
          (part) => part.trim() == word || part.trim().endsWith(' as $word')));

  bool _isImportedFunction(String word) => lines.any((line) {
        if (!line.contains(word)) return false;
        final import = _importsFrom.firstMatch(line);
        return import != null &&
            import[2]!.split(',').any((part) => part.trim() == word) &&
            (pythonMembers[import[1]] ?? const []).contains(word) &&
            !pythonProperties.contains(word);
      });

  /// Looks up how [word] is used in the document. Where it is defined counts
  /// for more than where it is called.
  _Use _useOf(String word, {required bool isPython, required bool isMember}) {
    final language = isPython ? _Language.python : _Language.javascript;
    final name =
        RegExp('(?<![\\w\$])${RegExp.escape(word)}(?![\\w\$])', unicode: true);
    _Use result = (kind: _Kind.unknown, parameters: null);
    for (var row = 0; row < lines.length; row++) {
      final text = lines[row];
      if (!text.contains(word)) continue;
      for (final match in name.allMatches(text)) {
        // Not the one that is being typed.
        if (row == line && match.end == column) continue;
        final scopes = _scopesAt(tokens[row], match.start);
        if (scopes.isNotEmpty && _languageOf(scopes) != language) continue;
        // The rest of it is enough. Patterns are slow on a very long line.
        final before =
            text.substring(math.max(0, match.start - 300), match.start);
        final after =
            text.substring(match.end, math.min(text.length, match.end + 300));
        final use = _useAt(row, before, after, scopes,
            isPython: isPython, isMember: isMember);
        if (use.kind.index > result.kind.index) result = use;
      }
    }
    return result;
  }

  _Use _useAt(int row, String before, String after, List<String> scopes,
      {required bool isPython, required bool isMember}) {
    const nothing = (kind: _Kind.unknown, parameters: null);
    const value = (kind: _Kind.value, parameters: null);
    final parameters = _parameterList.firstMatch(after)?[1];
    if (_classDefinition.hasMatch(before)) {
      return isMember
          ? nothing
          : (
              kind: _Kind.type,
              parameters: _constructorParameters(row, after, isPython)
            );
    }
    if (isPython && _pythonDefinition.hasMatch(before)) {
      final decorator = row == 0 ? '' : lines[row - 1];
      final isMethod = _pythonSelf.hasMatch(parameters ?? '') ||
          decorator.trim() == '@staticmethod';
      if (isMethod != isMember) return nothing;
      return _pythonProperty.hasMatch(decorator)
          ? value
          : (
              kind: _Kind.function,
              parameters: parameters?.replaceFirst(_pythonSelf, '')
            );
    }
    if (_hasScope(scopes, 'meta.definition.method')) {
      if (!isMember) return nothing;
      return RegExp(r'\b(?:get|set)\s+$').hasMatch(before)
          ? value
          : (kind: _Kind.function, parameters: parameters);
    }
    if (!isPython && _javaScriptDefinition.hasMatch(before)) {
      return isMember
          ? nothing
          : (kind: _Kind.function, parameters: parameters);
    }

    final isKey = after.trimLeft().startsWith(':') &&
        (isPython
            ? before.trim().isEmpty
            : RegExp(r'(?:^|[{,])\s*$').hasMatch(before));
    final isAfterDot = before.endsWith('.') && !before.endsWith('...');
    if ((isAfterDot || isKey) != isMember) return nothing;
    if (!isMember &&
        (_hasScope(scopes, 'variable.parameter') ||
            _loopStart.hasMatch(before) ||
            isPython && _inParameters.hasMatch(before))) {
      return value;
    }
    // Not the name of what is given to a function: `sorted(names, key=...)`.
    if (!isPython || isMember || !_inCall.hasMatch(before)) {
      final assigned = _assigned.firstMatch(after)?[1] ??
          (isKey ? after.trimLeft().substring(1).trimLeft() : null);
      if (assigned != null) {
        final function = _functionValue.firstMatch(assigned);
        return function == null
            ? value
            : (
                kind: _Kind.function,
                parameters:
                    function[1] ?? function[2] ?? function[3] ?? function[4]
              );
      }
    }
    return after.startsWith('(')
        ? (kind: _Kind.called, parameters: null)
        : nothing;
  }

  /// What a new one of the class on [row] needs, or null if it can't be known.
  String? _constructorParameters(int row, String after, bool isPython) {
    final constructor = RegExp(isPython
        ? r'^\s+def\s+__init__\s*\(([^)]*)'
        : r'^\s*constructor\s*\(([^)]*)');
    final end = RegExp(isPython ? r'^\S' : r'^\}');
    for (var i = row + 1; i < lines.length && !end.hasMatch(lines[i]); i++) {
      final found = constructor.firstMatch(lines[i]);
      if (found != null) return found[1]!.replaceFirst(_pythonSelf, '');
    }
    final hasParent = isPython
        ? RegExp(r'^\s*\(\s*\w').hasMatch(after)
        : after.contains(RegExp(r'\bextends\b'));
    return hasParent ? null : '';
  }
}
