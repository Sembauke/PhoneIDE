part of 'editor.dart';

/// A guess at the rest of the word at [offset] of the field at [position].
class _ActiveSuggestion {
  const _ActiveSuggestion(this.position, this.offset, this.suggestion);
  final RegionPosition position;
  final int offset;
  final Suggestion suggestion;

  /// Whether it only moves the cursor.
  bool get isStep => suggestion.past > 0;
}

/// How long typing has to stop before the button that goes past closing code
/// or ends a value comes. It would be there all the time otherwise.
const _stepDelay = Duration(milliseconds: 500);

extension _EditorSuggestions on EditorState {
  /// Shows how the code can go on after a change at [position].
  void _suggest(RegionPosition position, {RegionPosition? changed}) {
    _showSuggestion(_findSuggestion(position), changed: changed);
    _revealSuggestion();
    if (_suggestion.value == null) _showStepLater(position);
  }

  void _showStepLater(RegionPosition position) {
    if (!widget.options.showSuggestions) return;
    final value = _controller(position).value;
    _stepTimer = Timer(_stepDelay, () {
      final now = _controller(position).value;
      // Keyboards also finish a word without changing it.
      if (mounted &&
          now.text == value.text &&
          now.selection == value.selection) {
        _showStep(position);
      }
    });
  }

  void _showStep(RegionPosition position) {
    _showSuggestion(_findSuggestion(position, isStep: true));
    // The text is the same, but the code may have to be wider for the button.
    _rebuild();
    _revealSuggestion();
  }

  _ActiveSuggestion? _findSuggestion(RegionPosition position,
      {bool isStep = false}) {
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
    final suggestion = (isStep ? stepAt : suggestAt)(
        widget.defaultLanguage,
        code.lines,
        code.tokens,
        code.firstLine + row,
        offset - (before.lastIndexOf('\n') + 1));
    // The code below can be in a part that can't be edited.
    return suggestion == null ||
            offset + suggestion.past > controller.text.length
        ? null
        : _ActiveSuggestion(position, offset, suggestion);
  }

  /// Shows [next]. The fields have to be told, unless all of them or the one
  /// that [changed] are being rebuilt already.
  void _showSuggestion(_ActiveSuggestion? next,
      {bool notify = true, RegionPosition? changed}) {
    _stepTimer?.cancel();
    if (next == null && _suggestion.value == null) return;
    _suggestion.value = next;
    for (final position in RegionPosition.values) {
      _controller(position).hideRestOfLine(
          next?.position == position && !next!.isStep ? next.offset : null,
          notify: notify && position != changed);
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
    if (active.isStep) {
      controller.value = controller.value.copyWith(
          selection:
              TextSelection.collapsed(offset: active.offset + suggestion.past),
          composing: TextRange.empty);
      _revealCaretSideways();
      _revealCaretRow();
      // The next one is at the same place, so more taps go further.
      _showStep(active.position);
      return;
    }
    if (_isPython) {
      // A command is ignored while the keyboard is still composing a word.
      if (controller.value.composing.isValid) controller.clearComposing();
      _insertText(suggestion.text.substring(0, suggestion.caret),
          completes: true);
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
    // The end of a tag can follow its name right away.
    final next = _findSuggestion(active.position);
    if (next != null && next.suggestion.endsTag) {
      _showSuggestion(next);
      _rebuild();
      _revealSuggestion();
      return;
    }
    _showSuggestion(null);
    _showStepLater(active.position);
  }

  /// Scrolls to the row of the cursor, which can be below the view.
  void _revealCaretRow() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final controller = _controller(_activePosition);
      final render = _textLayout.region(_activePosition)?.render;
      if (render == null ||
          !render.attached ||
          !scrollController.hasClients ||
          !controller.selection.isValid) {
        return;
      }
      final scroll = scrollController.position;
      final view = scroll.context.storageContext.findRenderObject();
      final caret = render.getLocalRectForCaret(controller.selection.extent);
      final top = render.localToGlobal(caret.topLeft, ancestor: view).dy;
      final below = top + caret.height - scroll.viewportDimension;
      final move = below > 0 ? below : math.min(top, 0.0);
      if (move == 0) return;
      scrollController
          .jumpTo((scroll.pixels + move).clamp(0.0, scroll.maxScrollExtent));
    });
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
    final place = _SuggestionPlace.measure(text, offset,
        active?.suggestion.text ?? '', style, scaler, _tabWidth, _viewportWidth,
        isStep: active?.isStep ?? false);
    final width = place.left + place.width + _contentPadding + _caretClearance;
    return active == null ? _slideBack(width, text, style, scaler) : width;
  }

  /// Keeps the view where it is when the code gets less wide than what is in
  /// it, and moves it back. Without that it would jump.
  double _slideBack(
      double width, String text, TextStyle style, TextScaler scaler) {
    final scroll = horizontalController.position;
    final needed = math.max(
        width,
        _widthCache.measure(_currentDocument, style, scaler,
            tabWidth: _tabWidth));
    final end = math.max(0.0, needed - _viewportWidth);
    if (scroll.pixels <= end + .5 ||
        axisDirectionIsReversed(scroll.axisDirection) ||
        MediaQuery.disableAnimationsOf(context)) {
      return width;
    }
    if (!_isSlidingBack) {
      _isSlidingBack = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (mounted && horizontalController.hasClients) {
          await horizontalController.animateTo(end,
              duration: const Duration(milliseconds: 120),
              curve: Curves.easeOut);
        }
        _isSlidingBack = false;
        if (mounted) _rebuild();
      });
    }
    return scroll.pixels + _viewportWidth;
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
          _viewportWidth,
          isStep: active.isStep);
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
        horizontalController
            .animateTo(to,
                duration: const Duration(milliseconds: 120),
                curve: Curves.easeOut)
            .then((_) => _revealAfterTouch(active, to));
      }
    });
  }

  /// A finger on the code stops the view on its way [to] the button. Goes on
  /// once it is lifted, unless it has scrolled.
  void _revealAfterTouch(_ActiveSuggestion active, double to) {
    bool isStopped() =>
        mounted &&
        identical(_suggestion.value, active) &&
        horizontalController.hasClients;
    if (!isStopped() || (horizontalController.offset - to).abs() < 1) return;
    final offset = horizontalController.offset;
    final router = GestureBinding.instance.pointerRouter;
    void onPointer(PointerEvent event) {
      if (event is! PointerUpEvent && event is! PointerCancelEvent) return;
      router.removeGlobalRoute(onPointer);
      if (isStopped() && horizontalController.offset == offset) {
        _revealSuggestion();
      }
    }

    router.addGlobalRoute(onPointer);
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
  const _SuggestionPlace(
      this.left, this.wordWidth, this.restWidth, this.buttonSize,
      {this.coversCode = false});

  factory _SuggestionPlace.measure(String text, int offset, String suggestion,
      TextStyle style, TextScaler scaler, int? tabWidth, double viewport,
      {bool isStep = false}) {
    double widthOf(String text) => _measureText(text, style, scaler,
        StrutStyle.fromTextStyle(style, forceStrutHeight: true));
    final height =
        math.min(scaler.scale(style.fontSize!) * style.height!, _largestLine);
    final button = Size(height * 1.35, height - 2);
    // The button always fits, however long the code after the cursor is.
    final most = viewport -
        codeBefore -
        gap -
        button.width -
        _contentPadding -
        _caretClearance;
    // Rather a part of the suggestion than a part of the code.
    final rest = widthOf(_restOfLine(text, offset)).ceilToDouble();
    final left = _contentPadding +
        widthOf(_expandTabs(_lineBefore(text, offset), tabWidth));
    if (isStep) {
      return _SuggestionPlace(
          left, 0, math.min(rest, math.max(most, 0)), button,
          coversCode: rest > most);
    }
    final word = math.min(
        widthOf(suggestion).ceilToDouble(), math.max(most - rest, _leastWord));
    return _SuggestionPlace(
        left, word, math.min(rest, math.max(most - word, 0)), button);
  }

  /// How much of the code before the cursor stays in view.
  static const codeBefore = 24.0;
  static const gap = 8.0;
  static const _largestLine = 40.0;
  static const _leastWord = 40.0;

  final double left;
  final double wordWidth;
  final double restWidth;
  final Size buttonSize;

  /// Whether the closing code is too wide to have the button after it.
  final bool coversCode;
  double get width => wordWidth + restWidth + gap + buttonSize.width;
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
      required this.onAccept,
      required this.onDismiss});
  final ValueListenable<_ActiveSuggestion?> active;
  final _DocumentRegion region;
  final TextEditingControllerIDE controller;
  final _EditorTextLayout layout;
  final TextStyle style;
  final EditorOptions options;
  final int? tabWidth;
  final double viewportWidth;
  final VoidCallback onAccept;
  final VoidCallback onDismiss;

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
    final scaler = MediaQuery.textScalerOf(context);
    final height = scaler.scale(widget.style.fontSize!) * widget.style.height!;
    // All lines are as high, also one that hasn't been laid out yet.
    final line = widget.layout.box(active.position, row) ??
        Rect.fromLTWH(0, row * height, 0, height);
    final place = _SuggestionPlace.measure(
        text,
        active.offset,
        active.suggestion.text,
        widget.style,
        scaler,
        widget.tabWidth,
        widget.viewportWidth,
        isStep: active.isStep);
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
    final code = Rect.fromLTWH(left, line.top, place.wordWidth, line.height);
    final target = _targetAround(button, line, row, scaler);
    final color = options.cursorColor ?? options.textColor;
    final word = active.suggestion.word;
    void accept() =>
        _accept(active.isStep ? target : code.expandToInclude(target));

    Widget codeAt(Rect rect, String key, List<TextSpan> spans) =>
        Positioned.fromRect(
          rect: rect,
          child: IgnorePointer(
            child: ExcludeSemantics(
              child: Text.rich(
                key: ValueKey(key),
                TextSpan(children: spans),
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
        );

    return [
      if (!active.isStep)
        codeAt(code, 'phone-ide-suggestion-text', [
          TextSpan(
              text: active.suggestion.text,
              style: TextStyle(
                  color: options.suggestionColor ??
                      options.textColor.withValues(alpha: .5))),
        ]),
      // The code after the cursor moves over to make room.
      if (!active.isStep && place.restWidth > 0)
        codeAt(
            Rect.fromLTWH(code.right, line.top, place.restWidth, line.height),
            'phone-ide-suggestion-rest',
            widget.controller.restOfLine(active.offset)),
      if (!active.isStep && place.restWidth > 0 && render != null)
        Positioned.fromRect(
          rect:
              Rect.fromLTWH(code.right, line.top, place.restWidth, line.height),
          child: GestureDetector(
            excludeFromSemantics: true,
            behavior: HitTestBehavior.translucent,
            onTapUp: (details) {
              render.selectPositionAt(
                  from: details.globalPosition - Offset(place.wordWidth, 0),
                  cause: SelectionChangedCause.tap);
              // The preview also goes when the cursor stays where it was.
              widget.onDismiss();
            },
          ),
        ),
      if (place.coversCode)
        Positioned.fromRect(
            rect: Rect.fromLTWH(button.left - _SuggestionPlace.gap, line.top,
                widget.viewportWidth, line.height),
            child: IgnorePointer(
                child: ColoredBox(
                    color: (widget.region.position == RegionPosition.inner
                            ? options.regionOptions?.color
                            : null) ??
                        options.backgroundColor))),
      Positioned.fromRect(
          rect: button,
          child: IgnorePointer(child: _SuggestionButton(color: color))),
      // The field below gets what isn't a tap, such as a long press.
      if (!active.isStep)
        Positioned.fromRect(
          rect: code,
          child: _SuggestionTap(
              key: const ValueKey('phone-ide-suggestion'), onTap: accept),
        ),
      Positioned.fromRect(
        rect: target,
        child: Semantics(
          container: true,
          button: true,
          // It would be read out after every pause.
          liveRegion: !active.isStep && !active.suggestion.endsValue,
          sortKey: const OrdinalSortKey(1),
          label: active.isStep
              ? options.stepLabel?.call(word) ?? 'Go past $word'
              : options.suggestionLabel?.call(word) ?? 'Complete $word',
          onTap: accept,
          child: _SuggestionTap(
              key: const ValueKey('phone-ide-suggestion-button'),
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
        // Measuring thousands of characters takes long.
        widget.region.lines[other].length < 500 &&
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

class _SuggestionTap extends StatelessWidget {
  const _SuggestionTap({super.key, required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => RawGestureDetector(
        excludeFromSemantics: true,
        behavior: HitTestBehavior.translucent,
        gestures: {
          _SuggestionTapRecognizer:
              GestureRecognizerFactoryWithHandlers<_SuggestionTapRecognizer>(
                  _SuggestionTapRecognizer.new,
                  (recognizer) => recognizer.onTap = onTap),
        },
      );
}

class _SuggestionTapRecognizer extends TapGestureRecognizer {
  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    // The field takes a slow click for the start of a selection.
    if (event.kind == PointerDeviceKind.mouse) {
      resolve(GestureDisposition.accepted);
    }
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
