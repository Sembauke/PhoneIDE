import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phone_ide/controller/custom_text_controller.dart';
import 'package:phone_ide/highlighting/textmate_highlighter_registry.dart';
import 'package:phone_ide/phone_ide.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('TextEditingControllerIDE', () {
    testWidgets('gets its colors once the grammars have loaded',
        (tester) async {
      final registry = TextMateHighlighterRegistry.instance
        ..configureForTests();
      final controller = TextEditingControllerIDE(language: 'js')
        ..text = 'const x = 1;';
      addTearDown(controller.dispose);
      await tester.pumpWidget(const SizedBox());
      TextSpan render() => controller.buildTextSpan(
          context: tester.element(find.byType(SizedBox)),
          withComposing: false);

      expect(render().children, isNull);
      await tester.runAsync(registry.initialize);
      expect(render().children, isNotEmpty);
    });

    testWidgets('gives plain text the foreground of its theme',
        (tester) async {
      final controller = TextEditingControllerIDE(language: 'txt')
        ..text = 'hello'
        ..syntaxTheme = EditorSyntaxTheme.everforestDark
            .copyWith(foreground: Colors.black);
      addTearDown(controller.dispose);
      await tester.pumpWidget(const SizedBox());
      final span = controller.buildTextSpan(
          context: tester.element(find.byType(SizedBox)),
          style: const TextStyle(color: Colors.white),
          withComposing: false);

      expect(span.toPlainText(), 'hello');
      expect(span.style?.color, Colors.black);
    });
  });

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
      final callSpan =
          leaves.firstWhere((leaf) => leaf.text.contains('log'));
      final cssPropertySpan =
          leaves.firstWhere((leaf) => leaf.text.contains('color'));

      expect(ifSpan.style.color, const Color(0xFFE67E80));
      expect(commentSpan.style.color, const Color(0xFF859289));
      expect(callSpan.style.color, const Color(0xFFA7C080));
      expect(cssPropertySpan.style.color, const Color(0xFF83C092));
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
        'highlights a percentage value in one color, and an '
        'extended color name like any other color name',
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
      final number = leaves.firstWhere((leaf) => leaf.text == '80%');
      final extendedColor =
          leaves.firstWhere((leaf) => leaf.text.contains('burlywood'));

      expect(number.style.color, const Color(0xFFD699B6));
      expect(extendedColor.style.color, const Color(0xFFDBBC7F));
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

      expect(bodySelector.style.color, const Color(0xFFE69875));
      expect(menuSelector.style.color, const Color(0xFFE69875));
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
