/// Classifies a locally reviewed move using Chess.com-style NAGs.
int? classifyLocalMove({
  required int centipawnLoss,
  required bool isSoundSacrifice,
  required bool isBestMove,
}) {
  if (isSoundSacrifice && centipawnLoss <= 50) return 3;
  if (centipawnLoss >= 300) return 4;
  if (centipawnLoss >= 100) return 2;
  if (centipawnLoss >= 50) return 6;
  if (isBestMove) return 1;
  return null;
}

const localReviewNags = {1, 2, 3, 4, 6};
