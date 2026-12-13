import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lichess_mobile/src/model/common/chess.dart';
import 'package:lichess_mobile/src/model/game/game_board_params.dart';
import 'package:lichess_mobile/src/model/settings/board_preferences.dart';
import 'package:lichess_mobile/src/utils/navigation.dart';
import 'package:lichess_mobile/src/widgets/board.dart';
import 'package:lichess_mobile/src/widgets/game_layout.dart';
import 'package:material_ui/material_ui.dart';

import '../test_provider_scope.dart';

void main() {
  group('iOS back swipe', () {
    Future<void> pushBoardScreen(
      WidgetTester tester,
      GameBoardParams boardParams, {
      double sideMargin = 0,
    }) async {
      final app = await makeTestProviderScope(
        tester,
        child: MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push(
                buildScreenRoute<void>(
                  screen: Scaffold(
                    body: Padding(
                      padding: EdgeInsets.symmetric(horizontal: sideMargin),
                      child: GameLayout(
                        orientation: Side.white,
                        boardParams: boardParams,
                        topTable: const SizedBox(height: 100, child: Text('Top table')),
                        bottomTable: const SizedBox(height: 100, child: Text('Bottom table')),
                      ),
                    ),
                  ),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      );
      await tester.pumpWidget(app);
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.byType(Chessboard), findsOneWidget);
    }

    final interactiveParams = GameBoardParams.interactive(
      variant: Variant.standard,
      position: Chess.initial,
      playerSide: PlayerSide.white,
      onMove: (_, {viaDragAndDrop}) {},
    );
    const readonlyParams = GameBoardParams.readonly(
      variant: Variant.standard,
      position: Chess.initial,
    );

    testWidgets('does not pop the screen when the drag starts on an interactive board', (
      tester,
    ) async {
      await pushBoardScreen(tester, interactiveParams);

      final boardRect = tester.getRect(find.byType(Chessboard));
      await tester.dragFrom(Offset(boardRect.left + 5, boardRect.center.dy), const Offset(300, 0));
      await tester.pumpAndSettle();

      expect(find.byType(Chessboard), findsOneWidget);
    }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));

    testWidgets('pops the screen when the drag starts on a non-interactive board', (tester) async {
      await pushBoardScreen(tester, readonlyParams);

      final boardRect = tester.getRect(find.byType(Chessboard));
      await tester.dragFrom(Offset(boardRect.left + 5, boardRect.center.dy), const Offset(300, 0));
      await tester.pumpAndSettle();

      expect(find.byType(Chessboard), findsNothing);
    }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));

    testWidgets('pops the screen when the drag starts outside of the board', (tester) async {
      await pushBoardScreen(tester, interactiveParams);

      final boardRect = tester.getRect(find.byType(Chessboard));
      await tester.dragFrom(Offset(5, boardRect.top - 20), const Offset(300, 0));
      await tester.pumpAndSettle();

      expect(find.byType(Chessboard), findsNothing);
    }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));

    testWidgets('does not pop the screen when the drag starts beside an interactive board', (
      tester,
    ) async {
      await pushBoardScreen(tester, interactiveParams, sideMargin: 12);

      final boardRect = tester.getRect(find.byType(Chessboard));
      expect(boardRect.left, greaterThanOrEqualTo(12));
      await tester.dragFrom(Offset(5, boardRect.center.dy), const Offset(300, 0));
      await tester.pumpAndSettle();

      expect(find.byType(Chessboard), findsOneWidget);
    }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));

    testWidgets('pops the screen when the drag starts beside a non-interactive board', (
      tester,
    ) async {
      await pushBoardScreen(tester, readonlyParams, sideMargin: 12);

      final boardRect = tester.getRect(find.byType(Chessboard));
      await tester.dragFrom(Offset(5, boardRect.center.dy), const Offset(300, 0));
      await tester.pumpAndSettle();

      expect(find.byType(Chessboard), findsNothing);
    }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));

    testWidgets('pops the screen when the drag starts beside an inset board, above it', (
      tester,
    ) async {
      await pushBoardScreen(tester, interactiveParams, sideMargin: 12);

      final boardRect = tester.getRect(find.byType(Chessboard));
      await tester.dragFrom(Offset(5, boardRect.top - 20), const Offset(300, 0));
      await tester.pumpAndSettle();

      expect(find.byType(Chessboard), findsNothing);
    }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));
  });

  testWidgets('Gotham toolbar selects arrow color, celebrates, and bends knight arrows', (
    tester,
  ) async {
    final boardPrefs = BoardPrefs.defaults;
    final controller = ChessboardController(
      game: buildGameData(
        fen: Chess.initial.fen,
        variant: Variant.standard,
        position: Chess.initial,
        playerSide: PlayerSide.white,
        castlingMethod: boardPrefs.castlingMethod,
        boardHighlights: boardPrefs.boardHighlights,
      ),
    );
    var celebrationCount = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: BoardWidget(
              size: 320.0,
              orientation: Side.white,
              controller: controller,
              settings: boardPrefs.toBoardSettings(
                Variant.standard,
                appBrightness: Brightness.light,
              ),
              showGothamToolbar: true,
              onRookCelebration: () => celebrationCount++,
            ),
          ),
        ),
      ),
    );

    final boardRect = tester.getRect(find.byType(Chessboard));
    final toolbarButtonRect = tester.getRect(find.byTooltip('blue'));
    expect(toolbarButtonRect.bottom, lessThanOrEqualTo(boardRect.top));

    await tester.tap(find.byTooltip('blue'));
    await tester.pump();
    expect(
      tester.widget<Chessboard>(find.byType(Chessboard)).settings.drawShape.newShapeColor,
      ShapeColor.blue.color,
    );

    await tester.tap(find.text('♜!!'));
    await tester.pump();
    expect(celebrationCount, 1);
    final stickerFinder = find.byWidgetPredicate((widget) {
      if (widget is! Image) return false;
      final imageProvider = widget.image;
      return imageProvider is AssetImage &&
          imageProvider.assetName == 'assets/gotham/tiktok_sticker_2026-12-12_20-44-59.webp';
    });
    expect(stickerFinder, findsOneWidget);

    // The test drives the same completed-shape notification emitted by chessground's gesture.
    // ignore: invalid_use_of_internal_member
    controller.drawnShapesNotifier.value = {
      const Arrow(color: Color(0xAA15781B), orig: Square.e4, dest: Square.g5),
    };
    await tester.pump();

    final drawnShapes = tester
        .widgetList<BoardShapeWidget>(find.byType(BoardShapeWidget))
        .map((boardShape) => boardShape.shape)
        .toList();
    expect(drawnShapes.whereType<Arrow>(), isEmpty);
    expect(drawnShapes.whereType<CustomShape>(), hasLength(4));

    // ignore: invalid_use_of_internal_member
    controller.drawnShapesNotifier.value = {
      const Arrow(color: Color(0xAA15781B), orig: Square.e2, dest: Square.e4),
    };
    await tester.pump();
    final straightArrowShapes = tester
        .widgetList<BoardShapeWidget>(find.byType(BoardShapeWidget))
        .map((boardShape) => boardShape.shape)
        .toList();
    expect(straightArrowShapes.whereType<Arrow>(), hasLength(1));
    expect(straightArrowShapes.whereType<CustomShape>(), isEmpty);

    await tester.pump(const Duration(milliseconds: 2200));
    expect(stickerFinder, findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });
}
