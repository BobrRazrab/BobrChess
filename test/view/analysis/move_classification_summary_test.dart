import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lichess_mobile/src/model/common/chess.dart';
import 'package:lichess_mobile/src/model/common/node.dart';
import 'package:lichess_mobile/src/model/common/uci.dart';
import 'package:lichess_mobile/src/view/analysis/server_analysis.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('counts each NAG category on the game mainline', (tester) async {
    final root = Root(position: Chess.initial);
    var path = UciPath.empty;
    final moves = ['e2e4', 'e7e5', 'g1f3', 'b8c6', 'f1b5'];
    const nags = [3, 1, 6, 2, 4];

    for (var i = 0; i < moves.length; i++) {
      final (nextPath, _) = root.addMoveAt(path, Move.parse(moves[i])!);
      path = nextPath!;
      root.branchAt(path)!.nags = [nags[i]];
    }

    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: MoveClassificationSummary(root: root.view))),
    );
    final semantics = tester.ensureSemantics();
    addTearDown(semantics.dispose);

    for (final category in [
      'Brilliant',
      'Great',
      'Inaccuracy',
      'Mistake',
      'Blunder',
    ]) {
      expect(find.bySemanticsLabel('$category: 1'), findsOneWidget);
    }
  });
}
