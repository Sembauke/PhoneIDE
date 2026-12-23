import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phone_ide/highlighting/textmate_highlighter_registry.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('TextMateHighlighterRegistry', () {
    test('canonicalizes supported language aliases', () {
      expect(TextMateHighlighterRegistry.canonicalizeLanguage('HTML'), 'html');
      expect(TextMateHighlighterRegistry.canonicalizeLanguage('htm'), 'html');
      expect(TextMateHighlighterRegistry.canonicalizeLanguage('css'), 'css');
      expect(
          TextMateHighlighterRegistry.canonicalizeLanguage(' PY '), 'python');
      expect(
          TextMateHighlighterRegistry.canonicalizeLanguage('JS'), 'javascript');
      expect(
        TextMateHighlighterRegistry.canonicalizeLanguage('javascript'),
        'javascript',
      );
      expect(TextMateHighlighterRegistry.canonicalizeLanguage('TSX'), 'tsx');
      expect(TextMateHighlighterRegistry.canonicalizeLanguage('jsx'), 'jsx');
      expect(TextMateHighlighterRegistry.canonicalizeLanguage('dart'), isNull);
      expect(TextMateHighlighterRegistry.canonicalizeLanguage('  '), isNull);
    });

    test('unsupported language falls back to plain text and logs once', () {
      final logs = <String>[];
      final registry = TextMateHighlighterRegistry.createForTests(
        logger: logs.add,
      );

      final first = registry.buildTextSpan(
        text: 'print("hello")',
        language: 'unsupported',
        style: const TextStyle(),
      );
      final second = registry.buildTextSpan(
        text: 'print("world")',
        language: 'unsupported',
        style: const TextStyle(),
      );

      expect(first.toPlainText(), 'print("hello")');
      expect(second.toPlainText(), 'print("world")');
      expect(
        logs.where((line) => line.contains('Unsupported language')).length,
        1,
      );
    });

    test('highlights embedded js and css inside html', () async {
      final registry = TextMateHighlighterRegistry.createForTests();

      await registry.initialize();

      final span = registry.buildTextSpan(
        text: '''
<script>
if (true) {}
// hello
console.log('hello world');
</script>
<style>
h1 { color: red; }
</style>
''',
        language: 'html',
        style: const TextStyle(color: Colors.white),
      );

      final leaves = _flattenTextSpans(span);

      final ifSpan = leaves.firstWhere((leaf) => leaf.text.contains('if'));
      final commentSpan =
          leaves.firstWhere((leaf) => leaf.text.contains('// hello'));
      // A built-in call like console.log reads as support.function.js, not
      // the more specific entity.name.function.js a user-defined function
      // gets, so it's colored differently (see scope_theme.dart).
      final builtinFunctionSpan =
          leaves.firstWhere((leaf) => leaf.text.contains('log'));
      final cssPropertySpan =
          leaves.firstWhere((leaf) => leaf.text.contains('color'));

      expect(ifSpan.style.color, const Color(0xFFC678DD));
      expect(commentSpan.style.color, const Color(0xFF7F848E));
      expect(builtinFunctionSpan.style.color, const Color(0xFF56B6C2));
      expect(cssPropertySpan.style.color, const Color(0xFFABB2BF));
    });

    test(
        'highlights correctly when only the packages/-prefixed asset path '
        'resolves, as when a host app depends on this package', () async {
      final registry = TextMateHighlighterRegistry.createForTests();
      registry.configureForTests(assetBundle: _PackagePrefixOnlyAssetBundle());
      await registry.initialize();

      final span = registry.buildTextSpan(
        text: '<p>hello</p>',
        language: 'html',
        style: const TextStyle(color: Colors.white),
      );

      final leaves = _flattenTextSpans(span);
      final tagSpan = leaves.firstWhere((leaf) => leaf.text.contains('p'));
      expect(tagSpan.style.color, isNot(Colors.white));
    });

    test(
        'highlights a percentage value and a non-standard color name as '
        'their own real-theme colors, not as plain text or a keyword',
        () async {
      final registry = TextMateHighlighterRegistry.createForTests();
      await registry.initialize();

      final span = registry.buildTextSpan(
        text: '''
.menu {
  width: 80%;
  background-color: burlywood;
}
''',
        language: 'css',
        style: const TextStyle(color: Colors.white),
      );

      final leaves = _flattenTextSpans(span);
      final number = leaves.firstWhere((leaf) => leaf.text == '80');
      final unit = leaves.firstWhere((leaf) => leaf.text == '%');
      final nonStandardColor =
          leaves.firstWhere((leaf) => leaf.text.contains('burlywood'));

      expect(number.style.color, const Color(0xFFD19A66));
      expect(unit.style.color, const Color(0xFFE06C75));
      expect(nonStandardColor.style.color, const Color(0xFFFFFFFF));
    });

    test('highlights css selectors with selector color', () async {
      final registry = TextMateHighlighterRegistry.createForTests();
      await registry.initialize();

      final span = registry.buildTextSpan(
        text: '''
body {
  color: red;
}

.menu, h1 {
  text-align: center;
}
''',
        language: 'css',
        style: const TextStyle(color: Colors.white),
      );

      final leaves = _flattenTextSpans(span);
      final bodySelector =
          leaves.firstWhere((leaf) => leaf.text.contains('body'));
      final menuSelector =
          leaves.firstWhere((leaf) => leaf.text.contains('.menu'));

      expect(bodySelector.style.color, const Color(0xFFE06C75));
      expect(menuSelector.style.color, const Color(0xFFD19A66));
    });
  });
}

List<_TextLeaf> _flattenTextSpans(
  TextSpan span, {
  TextStyle inheritedStyle = const TextStyle(),
}) {
  final currentStyle = inheritedStyle.merge(span.style);
  final leaves = <_TextLeaf>[];

  final children = span.children;
  if (children != null && children.isNotEmpty) {
    for (final child in children) {
      if (child is TextSpan) {
        leaves.addAll(
          _flattenTextSpans(
            child,
            inheritedStyle: currentStyle,
          ),
        );
      }
    }
    return leaves;
  }

  final text = span.text;
  if (text != null && text.isNotEmpty) {
    leaves.add(_TextLeaf(text: text, style: currentStyle));
  }
  return leaves;
}

class _TextLeaf {
  const _TextLeaf({
    required this.text,
    required this.style,
  });

  final String text;
  final TextStyle style;
}

/// Serves assets only under the `packages/phone_ide/` prefix Flutter uses
/// for this package's own bundled assets when a host app depends on it,
/// rejecting the plain path that only resolves when this package is the
/// Flutter project's root (as in this package's own tests).
class _PackagePrefixOnlyAssetBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) {
    if (!key.startsWith('packages/phone_ide/')) {
      return Future<ByteData>.error(StateError('Not found: $key'));
    }
    return rootBundle.load(key.substring('packages/phone_ide/'.length));
  }

  @override
  Future<String> loadString(String key, {bool cache = true}) {
    if (!key.startsWith('packages/phone_ide/')) {
      return Future<String>.error(StateError('Not found: $key'));
    }
    return rootBundle.loadString(
      key.substring('packages/phone_ide/'.length),
      cache: cache,
    );
  }
}
