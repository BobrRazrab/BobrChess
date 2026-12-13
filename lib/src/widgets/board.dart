import 'dart:async';
import 'dart:math' as math;

import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter/gestures.dart';
import 'package:lichess_mobile/src/model/common/chess.dart';
import 'package:lichess_mobile/src/model/settings/board_preferences.dart';
import 'package:lichess_mobile/src/widgets/android_gesture_exclusion.dart';
import 'package:material_ui/material_ui.dart';

/// A widget that displays an interactive chessboard driven by a [ChessboardController].
///
/// For a non-interactive board, use [StaticChessboard] instead. To disable user
/// interaction on this board (e.g. at the end of a game), drive the [controller]
/// with game data whose `playerSide` is [PlayerSide.none].
class const BoardWidget({
  required final double size,
  required final Side orientation,
  required final ChessboardSettings settings,

  /// Controller that drives the board position and game state.
  required final ChessboardController controller,

  /// Called when the user completes a move on the board.
  final void Function(Move, {bool? viaDragAndDrop})? onMove,

  /// External shapes to draw on the board (engine arrows, analysis annotations, etc.).
  final Set<Shape> shapes = const {},

  /// Move annotations to display on the board.
  final Map<Square, Annotation> annotations = const {},
  final bool showGothamToolbar = false,
  final void Function(ShapeColor color)? onShapeColorChanged,
  final VoidCallback? onRookCelebration,
  final int rookCelebrationId = 0,
  final Widget? boardOverlay,
  final String? error,
  final GlobalKey? boardKey,
}) extends StatefulWidget {
  @override
  State<BoardWidget> createState() => _BoardWidgetState();
}

/// The width of the strip along the leading edge of the screen where the iOS back swipe starts
/// (the private `_kBackGestureWidth` of the Cupertino page route), not counting the view padding.
const _kBackGestureWidth = 20.0;

ValueNotifier<Set<Shape>> _drawnShapesNotifier(ChessboardController controller) {
  // chessground has no public hook for replacing a completed user-drawn shape.
  // ignore: invalid_use_of_internal_member
  return controller.drawnShapesNotifier;
}

class _BoardWidgetState() extends State<BoardWidget> {
  /// Claims the pointers that touch down beside the board, see [_claimSideMarginPointer].
  final _sideMarginRecognizer = EagerGestureRecognizer();
  final Map<Arrow, Set<CustomShape>> _knightArrowShapes = {};

  bool _isIOS = false;
  late ShapeColor _shapeColor;
  Timer? _rookCelebrationTimer;
  OverlayEntry? _rookOverlayEntry;
  ModalRoute<Object?>? _route;
  bool _isTickerEnabled = true;
  TextDirection _textDirection = TextDirection.ltr;
  Size _screenSize = Size.zero;
  EdgeInsets _screenPadding = EdgeInsets.zero;

  @override
  void initState() {
    super.initState();
    GestureBinding.instance.pointerRouter.addGlobalRoute(_claimSideMarginPointer);
    _shapeColor = _shapeColorFor(widget.settings.drawShape.newShapeColor);
    if (widget.showGothamToolbar) {
      _drawnShapesNotifier(widget.controller).addListener(_normalizeKnightArrows);
    }
    if (widget.rookCelebrationId > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _celebrateRook();
      });
    }
  }

  @override
  void didUpdateWidget(BoardWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    final controllerChanged = oldWidget.controller != widget.controller;
    final toolbarChanged = oldWidget.showGothamToolbar != widget.showGothamToolbar;
    if (controllerChanged || toolbarChanged) {
      if (oldWidget.showGothamToolbar) {
        _drawnShapesNotifier(oldWidget.controller).removeListener(_normalizeKnightArrows);
      }
      if (widget.showGothamToolbar) {
        _drawnShapesNotifier(widget.controller).addListener(_normalizeKnightArrows);
      }
    }
    if (controllerChanged) {
      _knightArrowShapes.clear();
    }
    if ((controllerChanged || toolbarChanged) && widget.showGothamToolbar) {
      _normalizeKnightArrows();
    }
    if (oldWidget.settings.drawShape.newShapeColor != widget.settings.drawShape.newShapeColor) {
      _shapeColor = _shapeColorFor(widget.settings.drawShape.newShapeColor);
    }
    if (oldWidget.orientation != widget.orientation) {
      _rebuildKnightArrows();
    }
    if (oldWidget.rookCelebrationId != widget.rookCelebrationId) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _celebrateRook();
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _isIOS = Theme.of(context).platform == TargetPlatform.iOS;
    _route = ModalRoute.of(context);
    _isTickerEnabled = TickerMode.valuesOf(context).enabled;
    _textDirection = Directionality.of(context);
    _screenSize = MediaQuery.sizeOf(context);
    _screenPadding = MediaQuery.paddingOf(context);
  }

  @override
  void dispose() {
    if (widget.showGothamToolbar) {
      _drawnShapesNotifier(widget.controller).removeListener(_normalizeKnightArrows);
    }
    _rookCelebrationTimer?.cancel();
    _removeRookOverlay();
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_claimSideMarginPointer);
    _sideMarginRecognizer.dispose();
    super.dispose();
  }

  /// Claims a pointer that touches down between the board and the leading edge of the screen, in
  /// the strip where the iOS back swipe starts, like a touch on the board itself (see
  /// [_BoardPointerClaimRecognizer]).
  ///
  /// The board is usually inset from the screen edges by a small margin, where an edge swipe meant
  /// for the board would otherwise pop the screen. These touches miss the board, so they are
  /// caught by a global pointer route, which is called before the gesture arena of the pointer
  /// closes.
  void _claimSideMarginPointer(PointerEvent event) {
    if (event is! PointerDownEvent ||
        !_isIOS ||
        !_isTickerEnabled ||
        !(_route?.isCurrent ?? true) ||
        !widget.controller.interactive ||
        widget.controller.pendingPromotion != null) {
      return;
    }
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return;

    final boardRect = box.localToGlobal(Offset.zero) & box.size;
    final position = event.position;
    if (position.dy < boardRect.top || position.dy > boardRect.bottom) return;

    final isInSideMargin = switch (_textDirection) {
      TextDirection.ltr =>
        position.dx < boardRect.left && position.dx < _screenPadding.left + _kBackGestureWidth,
      TextDirection.rtl =>
        position.dx > boardRect.right &&
            position.dx > _screenSize.width - _screenPadding.right - _kBackGestureWidth,
    };
    if (isInSideMargin) {
      _sideMarginRecognizer.addPointer(event);
    }
  }

  @override
  Widget build(BuildContext context) {
    final BoardWidget(:controller, :size, :orientation, :boardOverlay, :error) = widget;
    final settings = widget.settings.copyWith(
      drawShape: DrawShapeOptions(
        enable: widget.settings.drawShape.enable,
        newShapeColor: _shapeColor.color,
      ),
    );
    final chessboard = Chessboard(
      key: widget.boardKey,
      controller: controller,
      size: size,
      orientation: orientation,
      onMove: widget.onMove,
      shapes: widget.shapes,
      annotations: widget.annotations,
      settings: settings,
    );

    // Chessground handles raw pointer events and doesn't enter the gesture arena.
    // We use a RawGestureDetector to claim the pointer events for the board, so that they don't
    // trigger a swipe gesture to pop the screen on iOS.
    final board = RawGestureDetector(
      gestures: {
        _BoardPointerClaimRecognizer:
            GestureRecognizerFactoryWithHandlers<_BoardPointerClaimRecognizer>(
              _BoardPointerClaimRecognizer.new,
              (recognizer) => recognizer.controller = controller,
            ),
      },
      child: Theme.of(context).platform == TargetPlatform.android
          ? AndroidBoardGesturesExclusion(
              controller: controller,
              orientation: orientation,
              size: size,
              child: chessboard,
            )
          : chessboard,
    );

    final overlay = boardOverlay ?? (error != null ? _ErrorWidget(errorMessage: error) : null);

    if (overlay != null || widget.showGothamToolbar) {
      return Stack(
        clipBehavior: Clip.none,
        children: [
          board,
          if (overlay != null)
            Positioned(
              left: 16.0,
              right: 16.0,
              top: 0,
              bottom: 0,
              child: Center(
                child: OverflowBox(maxHeight: double.infinity, child: overlay),
              ),
            ),
          if (widget.showGothamToolbar)
            Positioned(
              top: -44.0,
              right: 8.0,
              child: Material(
                color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.9),
                elevation: 3.0,
                borderRadius: BorderRadius.circular(20.0),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4.0),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final color in ShapeColor.values)
                        IconButton(
                          tooltip: color.name,
                          visualDensity: VisualDensity.compact,
                          constraints: const BoxConstraints.tightFor(width: 32.0, height: 36.0),
                          padding: EdgeInsets.zero,
                          onPressed: () {
                            setState(() => _shapeColor = color);
                            widget.onShapeColorChanged?.call(color);
                          },
                          icon: Icon(
                            color == _shapeColor ? Icons.check_circle : Icons.circle,
                            color: color.color,
                            size: 19.0,
                          ),
                        ),
                      TextButton(
                        onPressed: () => _celebrateRook(playSound: true),
                        style: TextButton.styleFrom(
                          minimumSize: Size.zero,
                          padding: const EdgeInsets.symmetric(horizontal: 5.0),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: const Text('♜!!'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      );
    }

    return board;
  }

  void _normalizeKnightArrows() {
    final notifier = _drawnShapesNotifier(widget.controller);
    final currentShapes = notifier.value;

    for (final entry in _knightArrowShapes.entries.toList()) {
      if (!entry.value.every(currentShapes.contains)) {
        _knightArrowShapes.remove(entry.key);
      }
    }

    if (!widget.showGothamToolbar) return;

    final updatedShapes = {...currentShapes};
    var changed = false;
    for (final shape in currentShapes) {
      if (shape is! Arrow || !_isKnightArrow(shape)) continue;
      changed = true;
      updatedShapes.remove(shape);
      final previousShapes = _knightArrowShapes.remove(shape);
      if (previousShapes != null) {
        updatedShapes.removeAll(previousShapes);
      } else {
        final replacement = _knightArrowShapesFor(shape, widget.orientation);
        _knightArrowShapes[shape] = replacement;
        updatedShapes.addAll(replacement);
      }
    }

    if (changed) notifier.value = updatedShapes;
  }

  void _rebuildKnightArrows() {
    if (_knightArrowShapes.isEmpty) return;
    final notifier = _drawnShapesNotifier(widget.controller);
    final updatedShapes = {...notifier.value};
    final replacements = <Arrow, Set<CustomShape>>{};
    for (final entry in _knightArrowShapes.entries) {
      updatedShapes.removeAll(entry.value);
      final replacement = _knightArrowShapesFor(entry.key, widget.orientation);
      replacements[entry.key] = replacement;
      updatedShapes.addAll(replacement);
    }
    _knightArrowShapes
      ..clear()
      ..addAll(replacements);
    notifier.value = updatedShapes;
  }

  bool _isKnightArrow(Arrow arrow) {
    final dx = (arrow.dest.file - arrow.orig.file).abs();
    final dy = (arrow.dest.rank.value - arrow.orig.rank.value).abs();
    return (dx == 2 && dy == 1) || (dx == 1 && dy == 2);
  }

  Set<CustomShape> _knightArrowShapesFor(Arrow arrow, Side orientation) {
    final fromFile = arrow.orig.file;
    final fromRank = arrow.orig.rank.value;
    final fileDelta = (arrow.dest.file - fromFile).sign;
    final rankDelta = (arrow.dest.rank.value - fromRank).sign;
    final steps = (arrow.dest.file - fromFile).abs() == 2
        ? [(fileDelta, 0), (fileDelta, 0), (0, rankDelta)]
        : [(0, rankDelta), (0, rankDelta), (fileDelta, 0)];
    final squares = <Square>[arrow.orig];
    var file = fromFile;
    var rank = fromRank;
    for (final (stepFile, stepRank) in steps) {
      file = File(file.value + stepFile);
      rank += stepRank;
      squares.add(
        Square.values.firstWhere(
          (square) => square.file == file && square.rank.value == rank,
        ),
      );
    }

    final pathDirections =
        <Square, ({_KnightArrowDirection? incoming, _KnightArrowDirection? outgoing})>{};
    for (var i = 0; i < squares.length - 1; i++) {
      final current = squares[i];
      final next = squares[i + 1];
      final direction = _directionBetween(current, next, orientation);
      pathDirections[current] = (
        incoming: pathDirections[current]?.incoming,
        outgoing: direction,
      );
      pathDirections[next] = (
        incoming: direction.opposite,
        outgoing: pathDirections[next]?.outgoing,
      );
    }

    return pathDirections.entries
        .map(
          (entry) => CustomShape(
            orig: entry.key,
            child: CustomPaint(
              painter: _KnightArrowTilePainter(
                color: arrow.color,
                incoming: entry.value.incoming,
                outgoing: entry.value.outgoing,
              ),
            ),
          ),
        )
        .toSet();
  }

  _KnightArrowDirection _directionBetween(Square from, Square to, Side orientation) {
    if (from.file != to.file) {
      final fileIncreases = to.file > from.file;
      final pointsRight = fileIncreases == (orientation == Side.white);
      return pointsRight ? _KnightArrowDirection.right : _KnightArrowDirection.left;
    }
    final rankIncreases = to.rank.value > from.rank.value;
    final pointsUp = rankIncreases == (orientation == Side.white);
    return pointsUp ? _KnightArrowDirection.up : _KnightArrowDirection.down;
  }

  void _celebrateRook({bool playSound = false}) {
    if (!mounted) return;
    _removeRookOverlay();
    final overlay = Overlay.of(context);
    final entry = OverlayEntry(
      builder: (context) => Positioned.fill(
        child: IgnorePointer(
          child: Center(
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0.0, end: 1.0),
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeOutBack,
              builder: (context, animation, child) => Opacity(
                opacity: animation,
                child: Transform.scale(scale: 0.55 + animation * 0.45, child: child),
              ),
              child: Image.asset(
                'assets/gotham/tiktok_sticker_2026-12-12_20-44-59.webp',
                width: MediaQuery.sizeOf(context).shortestSide * 0.68,
                height: MediaQuery.sizeOf(context).shortestSide * 0.68,
                fit: BoxFit.contain,
              ),
            ),
          ),
        ),
      ),
    );
    _rookOverlayEntry = entry;
    overlay.insert(entry);
    _rookCelebrationTimer = Timer(const Duration(milliseconds: 2200), _removeRookOverlay);
    if (playSound) widget.onRookCelebration?.call();
  }

  void _removeRookOverlay() {
    _rookCelebrationTimer?.cancel();
    _rookCelebrationTimer = null;
    final entry = _rookOverlayEntry;
    _rookOverlayEntry = null;
    if (entry != null) {
      entry.remove();
      entry.dispose();
    }
  }
}

ShapeColor _shapeColorFor(Color color) => ShapeColor.values.firstWhere(
  (shapeColor) => shapeColor.color == color,
  orElse: () => ShapeColor.green,
);

enum _KnightArrowDirection {
  left(Offset(-1.0, 0.0)),
  right(Offset(1.0, 0.0)),
  up(Offset(0.0, -1.0)),
  down(Offset(0.0, 1.0));

  const _KnightArrowDirection(this.offset);

  final Offset offset;

  _KnightArrowDirection get opposite => switch (this) {
    _KnightArrowDirection.left => _KnightArrowDirection.right,
    _KnightArrowDirection.right => _KnightArrowDirection.left,
    _KnightArrowDirection.up => _KnightArrowDirection.down,
    _KnightArrowDirection.down => _KnightArrowDirection.up,
  };
}

class _KnightArrowTilePainter extends CustomPainter {
  const _KnightArrowTilePainter({
    required this.color,
    required this.incoming,
    required this.outgoing,
  });

  final Color color;
  final _KnightArrowDirection? incoming;
  final _KnightArrowDirection? outgoing;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2.0, size.height / 2.0);
    final halfSize = size.width / 2.0;
    final paint = Paint()
      ..color = color
      ..strokeWidth = size.width / 4.0
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    if (outgoing != null) {
      final start = incoming == null
          ? center + outgoing!.offset * (size.width / 3.0)
          : center + incoming!.offset * halfSize;
      final end = center + outgoing!.offset * halfSize;
      if (incoming != null) canvas.drawLine(start, center, paint);
      canvas.drawLine(incoming == null ? start : center, end, paint);
      return;
    }

    final forward = incoming!.opposite.offset;
    final arrowTip = center;
    final angle = math.atan2(forward.dy, forward.dx);
    final arrowSize = size.width * 0.48;
    const arrowAngle = math.pi / 5.0;
    final arrowHead = Path()
      ..moveTo(arrowTip.dx, arrowTip.dy)
      ..lineTo(
        arrowTip.dx - arrowSize * math.cos(angle - arrowAngle),
        arrowTip.dy - arrowSize * math.sin(angle - arrowAngle),
      )
      ..lineTo(
        arrowTip.dx - arrowSize * math.cos(angle + arrowAngle),
        arrowTip.dy - arrowSize * math.sin(angle + arrowAngle),
      )
      ..close();
    final arrowOffset = forward * arrowSize * math.sin((math.pi - 2.0 * arrowAngle) / 2.0);
    canvas.drawLine(center + incoming!.offset * halfSize, arrowTip - arrowOffset, paint);
    canvas.drawPath(arrowHead, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_KnightArrowTilePainter oldDelegate) =>
      color != oldDelegate.color ||
      incoming != oldDelegate.incoming ||
      outgoing != oldDelegate.outgoing;
}

/// Claims the pointers that touch an interactive board down, unless the promotion selector is
/// shown: it is drawn inside the board and handles taps with gesture detectors, which must win.
///
/// A board that can't be played on doesn't claim its pointers, so that an edge swipe on it pops
/// the screen.
class _BoardPointerClaimRecognizer() extends EagerGestureRecognizer {
  ChessboardController? controller;

  @override
  bool isPointerAllowed(PointerDownEvent event) =>
      controller?.interactive == true &&
      controller?.pendingPromotion == null &&
      super.isPointerAllowed(event);
}

class const _ErrorWidget({required final String errorMessage}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: const BorderRadius.all(Radius.circular(10.0)),
      ),
      padding: const EdgeInsets.all(10.0),
      child: Text(errorMessage),
    );
  }
}

/// Executes a pending premove on [ctrl] if it is legal in [position], calling [onMove] via
/// [scheduleMicrotask] to avoid modifying Riverpod providers inside widget lifecycle callbacks.
/// Clears the premove if it is illegal.
void tryExecutePremove(ChessboardController ctrl, Position position, void Function(Move) onMove) {
  final premove = ctrl.premove;
  if (premove == null) return;
  if (position.isLegal(premove)) {
    if (premove is NormalMove && isPromotionPawnMove(position, premove)) {
      ctrl.premove = null;
      ctrl.pendingPromotion = premove;
    } else {
      ctrl.premove = null;
      scheduleMicrotask(() => onMove(premove));
    }
  } else {
    // Premove became illegal (e.g. after a takeback) — clear it.
    ctrl.premove = null;
  }
}

/// Builds a [GameData] object for the given position and variant, including legal moves, check status, and crazyhouse drops.
GameData buildGameData({
  required String fen,
  required Variant variant,
  required Position position,
  required PlayerSide playerSide,
  required CastlingMethod castlingMethod,
  required bool boardHighlights,
  Move? lastMove,
}) {
  return GameData(
    fen: fen,
    playerSide: playerSide,
    sideToMove: position.turn,
    validMoves: _makeLegalMoves(position, variant: variant, castlingMethod: castlingMethod),
    lastMove: lastMove,
    kingSquareInCheck: boardHighlights && position.isCheck
        ? position.board.kingOf(position.turn)
        : null,
    validDropSquares: variant == Variant.crazyhouse ? position.legalDrops.squares.toSet() : null,
  );
}

Map<Square, Set<Square>> _makeLegalMoves(
  Position pos, {
  required CastlingMethod castlingMethod,
  required Variant variant,
}) {
  final result = <Square, Set<Square>>{};
  for (final entry in pos.legalMoves.entries) {
    final dests = entry.value.squares;
    if (dests.isNotEmpty) {
      final from = entry.key;
      final destSet = dests.toSet();
      if (variant != Variant.chess960 &&
          from == pos.board.kingOf(pos.turn) &&
          entry.key.file == 4) {
        if (dests.contains(Square.a1)) {
          destSet.add(Square.c1);
        } else if (dests.contains(Square.a8)) {
          destSet.add(Square.c8);
        }
        if (dests.contains(Square.h1)) {
          destSet.add(Square.g1);
        } else if (dests.contains(Square.h8)) {
          destSet.add(Square.g8);
        }
        if (castlingMethod == CastlingMethod.kingTwoSquares) {
          destSet.removeAll([Square.a1, Square.h1, Square.a8, Square.h8]);
        }
      }
      result[from] = destSet;
    }
  }
  return result;
}
