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

  /// Shows [next]. The fields have to be told, unless they are being rebuilt
  /// already because of their own change.
  void _showSuggestion(_ActiveSuggestion? next, {bool notify = true}) {
    if (next == null && _suggestion.value == null) return;
    _suggestion.value = next;
    for (final position in RegionPosition.values) {
      _controller(position).hideRestOfLine(
          next?.position == position ? next!.offset : null,
          notify: notify);
    }
  }

  void _acceptSuggestion() {
    final active = _suggestion.value;
    if (active == null) return;
    _showSuggestion(null);
    final controller = _controller(active.position);
    final suggestion = active.suggestion;
    if (!_focusNodes[active.position]!.hasFocus ||
        controller.selection.extentOffset != active.offset) {
      return;
    }
    _activePosition = active.position;
    if (_isPython) {
      // A command is ignored while the keyboard is still composing a word.
      if (controller.value.composing.isValid) controller.clearComposing();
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
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _revealCaretSideways();
      });
    }
    _showSuggestion(null);
  }

  int? get _tabWidth => _isPython ? _pythonOptions.effectiveTabWidth : null;

  /// How wide the code has to be for the suggestion, or for the button of the
  /// next one if the view has moved to make room for it.
  double _suggestionWidth(TextStyle style, TextScaler scaler) {
    final active = _suggestion.value;
    final position = active?.position ?? _activePosition;
    final controller = _controller(position);
    final text = controller.text;
    final offset = active?.offset ?? controller.selection.extentOffset;
    if (offset < 0 || offset > text.length) return 0;
    if (active == null &&
        (!horizontalController.hasClients ||
            !_focusNodes[position]!.hasFocus ||
            !horizontalController.position.hasContentDimensions ||
            horizontalController.position.pixels <= 0)) {
      return 0;
    }
    final place = _SuggestionPlace.measure(
        text,
        offset,
        active?.suggestion.text ?? '',
        style,
        scaler,
        _tabWidth,
        _viewportWidth);
    return place.left + place.width + _contentPadding + _caretClearance;
  }

  /// Scrolls sideways if the button is out of view, keeping some of the code
  /// before the cursor in it.
  void _revealSuggestion({bool wait = true}) {
    final active = _suggestion.value;
    if (active == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (wait) {
        // After the field, which scrolls to its cursor at the end of a frame.
        _revealSuggestion(wait: false);
        WidgetsBinding.instance.scheduleFrame();
        return;
      }
      if (!mounted ||
          !identical(_suggestion.value, active) ||
          !horizontalController.hasClients) {
        return;
      }
      final place = _SuggestionPlace.measure(
          _controller(active.position).text,
          active.offset,
          active.suggestion.text,
          _style(context),
          MediaQuery.textScalerOf(context),
          _tabWidth,
          _viewportWidth);
      final scroll = horizontalController.position;
      final isReversed = axisDirectionIsReversed(scroll.axisDirection);
      final pixels =
          isReversed ? scroll.maxScrollExtent - scroll.pixels : scroll.pixels;
      final target = math
          .min(
              place.left +
                  place.width +
                  _contentPadding -
                  scroll.viewportDimension,
              place.left - _SuggestionPlace.codeBefore)
          .clamp(0.0, scroll.maxScrollExtent);
      if (target <= pixels) return;
      final to = isReversed ? scroll.maxScrollExtent - target : target;
      if (MediaQuery.disableAnimationsOf(context)) {
        horizontalController.jumpTo(to);
      } else {
        horizontalController.animateTo(to,
            duration: const Duration(milliseconds: 120), curve: Curves.easeOut);
      }
    });
  }
}

String _lineBefore(String text, int offset) => text.substring(
    offset == 0 ? 0 : text.lastIndexOf('\n', offset - 1) + 1, offset);

String _restOfLine(String text, int offset) {
  final end = text.indexOf('\n', offset);
  return text.substring(offset, end < 0 ? text.length : end).trimRight();
}

/// Where a suggestion goes in the code, without the padding above it.
class _SuggestionPlace {
  const _SuggestionPlace(this.left, this.textWidth, this.buttonSize);

  factory _SuggestionPlace.measure(String text, int offset, String suggestion,
      TextStyle style, TextScaler scaler, int? tabWidth, double viewport) {
    double widthOf(String text) => _measureText(text, style, scaler,
        StrutStyle.fromTextStyle(style, forceStrutHeight: true));
    final height =
        math.min(scaler.scale(style.fontSize!) * style.height!, _largestLine);
    final button = Size(height * 1.35, height - 2);
    // The button always fits, however long the suggestion is.
    final most = viewport -
        codeBefore -
        gap -
        button.width -
        _contentPadding -
        _caretClearance;
    return _SuggestionPlace(
        _contentPadding +
            widthOf(_expandTabs(_lineBefore(text, offset), tabWidth)),
        math.min(
            widthOf('$suggestion${_restOfLine(text, offset)}').ceilToDouble(),
            math.max(most, 0)),
        button);
  }

  /// How much of the code before the cursor stays in view.
  static const codeBefore = 24.0;
  static const gap = 8.0;
  static const _largestLine = 40.0;

  final double left;
  final double textWidth;
  final Size buttonSize;
  double get width => textWidth + gap + buttonSize.width;
}

/// The suggestion itself: faint code right after the cursor, and a button that
/// shows that it can be tapped. A tap on either accepts it.
class _InlineSuggestion extends StatefulWidget {
  const _InlineSuggestion(
      {required this.active,
      required this.region,
      required this.controller,
      required this.layout,
      required this.style,
      required this.options,
      required this.tabWidth,
      required this.viewportWidth,
      required this.onAccept});
  final ValueListenable<_ActiveSuggestion?> active;
  final _DocumentRegion region;
  final TextEditingControllerIDE controller;
  final _EditorTextLayout layout;
  final TextStyle style;
  final EditorOptions options;
  final int? tabWidth;
  final double viewportWidth;
  final VoidCallback onAccept;

  @override
  State<_InlineSuggestion> createState() => _InlineSuggestionState();
}

class _InlineSuggestionState extends State<_InlineSuggestion> {
  /// There is nothing else to tap after the button.
  static const _reachAfter = 24.0;

  /// Where the button was just tapped. The second tap of a double tap should
  /// not move the cursor.
  Rect? _tapped;
  Timer? _tappedTimer;

  void _accept(Rect target) {
    _tappedTimer?.cancel();
    _tappedTimer = Timer(kDoubleTapTimeout, () {
      if (mounted) setState(() => _tapped = null);
    });
    setState(() => _tapped = target);
    widget.onAccept();
  }

  @override
  void dispose() {
    _tappedTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Positioned.fill(
        child: Directionality(
          // Like the code, whatever the direction of the app is.
          textDirection: TextDirection.ltr,
          child: AnimatedBuilder(
            animation: Listenable.merge([widget.active, widget.layout]),
            builder: (context, _) => Stack(children: _children(context)),
          ),
        ),
      );

  List<Widget> _children(BuildContext context) {
    final active = widget.active.value;
    final text = widget.region.text;
    final options = widget.options;
    if (active == null ||
        active.position != widget.region.position ||
        active.offset > text.length) {
      final tapped = _tapped;
      return [
        if (tapped != null)
          Positioned.fromRect(
              rect: tapped,
              child: GestureDetector(
                  excludeFromSemantics: true,
                  behavior: HitTestBehavior.opaque,
                  onTap: () {})),
      ];
    }
    final row = '\n'.allMatches(text.substring(0, active.offset)).length;
    final line = widget.layout.box(active.position, row);
    if (line == null) return const [];

    final scaler = MediaQuery.textScalerOf(context);
    final place = _SuggestionPlace.measure(
        text,
        active.offset,
        active.suggestion.text,
        widget.style,
        scaler,
        widget.tabWidth,
        widget.viewportWidth);
    // Until the text that was just typed has been laid out, its measured
    // width is as good. Without it the suggestion would blink.
    final render = widget.layout.region(active.position)?.render;
    final left = render == null
        ? place.left
        : _contentPadding +
            render
                .getLocalRectForCaret(TextPosition(offset: active.offset))
                .left;
    final button = Rect.fromCenter(
        center: Offset(
            left + place.width - place.buttonSize.width / 2, line.center.dy),
        width: place.buttonSize.width,
        height: place.buttonSize.height);
    final code = Rect.fromLTRB(left, line.top, button.right, line.bottom);
    final target = _targetAround(button, line, row, scaler);
    final color = options.cursorColor ?? options.textColor;
    final word = active.suggestion.word;
    void accept() => _accept(code.expandToInclude(target));

    return [
      Positioned.fromRect(
        rect: Rect.fromLTWH(left, line.top, place.textWidth, line.height),
        child: IgnorePointer(
          child: ExcludeSemantics(
            child: Text.rich(
              key: const ValueKey('phone-ide-suggestion-text'),
              TextSpan(children: [
                TextSpan(
                    text: active.suggestion.text,
                    style: TextStyle(
                        color: options.suggestionColor ??
                            options.textColor.withValues(alpha: .5))),
                // The code after the cursor moves over to make room.
                ...widget.controller.restOfLine(active.offset),
              ]),
              style: widget.style,
              softWrap: false,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textScaler: scaler,
              strutStyle: StrutStyle.fromTextStyle(widget.style,
                  forceStrutHeight: true),
            ),
          ),
        ),
      ),
      Positioned.fromRect(
          rect: button,
          child: IgnorePointer(child: _SuggestionButton(color: color))),
      // The field below gets what isn't a tap, such as a long press.
      Positioned.fromRect(
        rect: code,
        child: GestureDetector(
            key: const ValueKey('phone-ide-suggestion'),
            excludeFromSemantics: true,
            behavior: HitTestBehavior.translucent,
            onTap: accept),
      ),
      Positioned.fromRect(
        rect: target,
        child: Semantics(
          container: true,
          button: true,
          liveRegion: true,
          sortKey: const OrdinalSortKey(1),
          label: options.suggestionLabel?.call(word) ?? 'Complete $word',
          onTap: accept,
          child: GestureDetector(
              key: const ValueKey('phone-ide-suggestion-button'),
              excludeFromSemantics: true,
              behavior: HitTestBehavior.translucent,
              onTap: accept),
        ),
      ),
    ];
  }

  /// The size of a finger, as far as there is no other code to tap there.
  Rect _targetAround(Rect button, Rect line, int row, TextScaler scaler) {
    const size = kMinInteractiveDimension;
    final target = Rect.fromLTRB(
        button.left - _SuggestionPlace.gap,
        line.top,
        math.max(button.right + _reachAfter,
            button.left - _SuggestionPlace.gap + size),
        line.bottom);
    // At most this much of another line, so that it can still be tapped.
    final reach =
        ((size - line.height) / 2).clamp(0.0, line.height * .4).toDouble();
    bool isFree(int other) =>
        other >= 0 &&
        other < widget.region.lineCount &&
        _contentPadding +
                _measureText(
                    _expandTabs(widget.region.lines[other], widget.tabWidth),
                    widget.style,
                    scaler,
                    StrutStyle.fromTextStyle(widget.style,
                        forceStrutHeight: true)) <
            target.left;
    return Rect.fromLTRB(
        target.left,
        target.top - (isFree(row - 1) ? reach : 0),
        target.right,
        target.bottom + (isFree(row + 1) ? reach : 0));
  }
}

class _SuggestionButton extends StatelessWidget {
  const _SuggestionButton({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) => DecoratedBox(
          decoration: BoxDecoration(
            color: color.withValues(alpha: .18),
            border: Border.all(color: color.withValues(alpha: .7)),
            borderRadius: BorderRadius.circular(constraints.maxHeight * .3),
          ),
          child: Icon(Icons.chevron_right_rounded,
              // It has to fit inside of the border to be in the middle.
              size: constraints.maxHeight * .85,
              color: color),
        ),
      );
}
