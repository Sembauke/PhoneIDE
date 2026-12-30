part of 'editor.dart';

/// A guess at the rest of the word at [offset] of the field at [position].
class _ActiveSuggestion {
  const _ActiveSuggestion(this.position, this.offset, this.suggestion);
  final RegionPosition position;
  final int offset;
  final Suggestion suggestion;
}

extension _EditorSuggestions on EditorState {
  _ActiveSuggestion? _findSuggestion(RegionPosition position) {
    final controller = _controller(position);
    final offset = controller.selection.extentOffset;
    if (!widget.options.showSuggestions ||
        !widget.options.isEditable ||
        !_focusNodes[position]!.hasFocus ||
        _performingHistory ||
        !controller.selection.isCollapsed ||
        offset <= 0 ||
        offset > controller.text.length) {
      return null;
    }
    final code = controller.tokenize();
    if (code == null) return null;
    final before = controller.text.substring(0, offset);
    final row = '\n'.allMatches(before).length;
    final suggestion = suggestAt(
        widget.defaultLanguage,
        code.lines,
        code.tokens,
        code.firstLine + row,
        offset - (before.lastIndexOf('\n') + 1));
    return suggestion == null
        ? null
        : _ActiveSuggestion(position, offset, suggestion);
  }

  void _acceptSuggestion() {
    final active = _suggestion.value;
    if (active == null) return;
    _suggestion.value = null;
    final controller = _controller(active.position);
    final suggestion = active.suggestion;
    if (controller.selection.extentOffset != active.offset) return;
    if (_isPython) {
      insertText(suggestion.text);
    } else {
      controller.value = TextEditingValue(
        text: controller.text
            .replaceRange(active.offset, active.offset, suggestion.text),
        selection:
            TextSelection.collapsed(offset: active.offset + suggestion.caret),
      );
      handleTextChange(controller.text, active.position,
          widget.options.regionOptions != null);
    }
    _suggestion.value = null;
  }

  /// How wide the line with the suggestion is, as if it was accepted.
  double _suggestionWidth(TextStyle style, TextScaler scaler) {
    final active = _suggestion.value;
    if (active == null) return 0;
    final text = _controller(active.position).text;
    if (active.offset > text.length) return 0;
    final start =
        active.offset == 0 ? 0 : text.lastIndexOf('\n', active.offset - 1) + 1;
    return _measureText(
            '${text.substring(start, active.offset)}${active.suggestion.text}${_restOfLine(text, active.offset)}',
            style,
            scaler,
            StrutStyle.fromTextStyle(style, forceStrutHeight: true)) +
        _SuggestionButton.widthFor(
            scaler.scale(style.fontSize!) * style.height!) +
        _contentPadding * 2 +
        _caretClearance;
  }

  /// Scrolls sideways if the suggestion is out of view, keeping some of the
  /// code before the cursor in it.
  void _revealSuggestion({bool again = true}) {
    final active = _suggestion.value;
    if (active == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !identical(_suggestion.value, active)) return;
      final render = _textLayout.region(active.position)?.render;
      if (render == null) {
        // The line is measured at the end of this frame.
        if (again) _revealSuggestion(again: false);
        WidgetsBinding.instance.scheduleFrame();
        return;
      }
      if (!horizontalController.hasClients) return;
      final caret = render
              .getLocalRectForCaret(TextPosition(offset: active.offset))
              .left +
          _contentPadding;
      final scroll = horizontalController.position;
      final end = _suggestionWidth(_style(context), render.textScaler);
      final target = math
          .min(end - scroll.viewportDimension,
              caret - scroll.viewportDimension / 3)
          .clamp(0.0, scroll.maxScrollExtent);
      if (target > scroll.pixels) {
        horizontalController.animateTo(target,
            duration: const Duration(milliseconds: 120), curve: Curves.easeOut);
      }
    });
  }
}

String _restOfLine(String text, int offset) {
  final end = text.indexOf('\n', offset);
  return text.substring(offset, end < 0 ? text.length : end).trimRight();
}

/// The suggestion itself: faint code right after the cursor, and a button that
/// shows that it can be tapped. A tap on either, or close to it, accepts it.
class _InlineSuggestion extends StatelessWidget {
  const _InlineSuggestion(
      {required this.active,
      required this.region,
      required this.layout,
      required this.style,
      required this.options,
      required this.background,
      required this.onAccept});
  final ValueListenable<_ActiveSuggestion?> active;
  final _DocumentRegion region;
  final _EditorTextLayout layout;
  final TextStyle style;
  final EditorOptions options;
  final Color background;
  final VoidCallback onAccept;

  /// How far outside of the line a tap still counts, for the size of a finger.
  static const _reach = 8.0;

  /// There is nothing else to tap after the button.
  static const _reachAfter = 24.0;
  static const _minimumWidth = 56.0;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: Listenable.merge([active, layout]),
        builder: (context, _) {
          final value = active.value;
          final render = layout.region(region.position)?.render;
          if (value == null ||
              value.position != region.position ||
              value.offset > region.text.length ||
              render == null) {
            return const SizedBox.shrink();
          }
          final caret =
              render.getLocalRectForCaret(TextPosition(offset: value.offset));
          final row =
              '\n'.allMatches(region.text.substring(0, value.offset)).length;
          final box = layout.box(region.position, row);
          if (box == null) return const SizedBox.shrink();
          final rest = _restOfLine(region.text, value.offset);
          final faint = style.copyWith(
              color: options.suggestionColor ??
                  options.textColor.withValues(alpha: .5));
          final top = math.min(_reach, box.top);
          return Positioned(
            left: caret.left + _contentPadding - _reach,
            top: box.top - top,
            height: box.height + top + _reach,
            child: Semantics(
              button: true,
              label: 'Complete with ${value.suggestion.text}',
              excludeSemantics: true,
              onTap: onAccept,
              child: GestureDetector(
                key: const ValueKey('phone-ide-suggestion'),
                behavior: HitTestBehavior.opaque,
                onTap: onAccept,
                child: Container(
                  constraints: const BoxConstraints(minWidth: _minimumWidth),
                  padding: EdgeInsets.fromLTRB(_reach, top, _reachAfter, 0),
                  alignment: Alignment.topLeft,
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    ColoredBox(
                      // What is after the cursor moves over to make room.
                      color: rest.isEmpty ? Colors.transparent : background,
                      child: Text.rich(
                        TextSpan(children: [
                          TextSpan(text: value.suggestion.text, style: faint),
                          TextSpan(text: rest, style: style),
                        ]),
                        style: style,
                        softWrap: false,
                        strutStyle: StrutStyle.fromTextStyle(style,
                            forceStrutHeight: true),
                      ),
                    ),
                    _SuggestionButton(
                        height: box.height,
                        color: options.cursorColor ?? options.textColor),
                  ]),
                ),
              ),
            ),
          );
        },
      );
}

class _SuggestionButton extends StatelessWidget {
  const _SuggestionButton({required this.height, required this.color});

  /// The height of the line that it is on.
  final double height;
  final Color color;

  static const _gap = 8.0;
  static double widthFor(double height) => _gap + height * 1.35;

  @override
  Widget build(BuildContext context) => Container(
        width: widthFor(height) - _gap,
        height: height - 2,
        margin: const EdgeInsets.only(left: _gap),
        decoration: BoxDecoration(
          color: color.withValues(alpha: .18),
          border: Border.all(color: color.withValues(alpha: .7)),
          borderRadius: BorderRadius.circular(height * .3),
        ),
        child: Icon(Icons.chevron_right_rounded,
            // It has to fit inside of the border to be in the middle.
            size: height * .8,
            color: color),
      );
}
