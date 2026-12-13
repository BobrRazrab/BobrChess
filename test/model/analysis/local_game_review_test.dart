import 'package:flutter_test/flutter_test.dart';
import 'package:lichess_mobile/src/model/analysis/local_game_review.dart';

void main() {
  test('classifies a sound sacrifice as brilliant', () {
    expect(
      classifyLocalMove(centipawnLoss: 40, isSoundSacrifice: true, isBestMove: false),
      3,
    );
  });

  test('classifies accurate best moves as great', () {
    expect(classifyLocalMove(centipawnLoss: 20, isSoundSacrifice: false, isBestMove: true), 1);
  });

  test('uses centipawn loss thresholds for inaccuracies, mistakes, and blunders', () {
    expect(classifyLocalMove(centipawnLoss: 50, isSoundSacrifice: false, isBestMove: false), 6);
    expect(classifyLocalMove(centipawnLoss: 100, isSoundSacrifice: false, isBestMove: false), 2);
    expect(classifyLocalMove(centipawnLoss: 300, isSoundSacrifice: false, isBestMove: false), 4);
  });

  test('does not classify ordinary moves or an unsound sacrifice as brilliant', () {
    expect(
      classifyLocalMove(centipawnLoss: 25, isSoundSacrifice: false, isBestMove: false),
      isNull,
    );
    expect(
      classifyLocalMove(centipawnLoss: 51, isSoundSacrifice: true, isBestMove: false),
      isNull,
    );
  });
}
