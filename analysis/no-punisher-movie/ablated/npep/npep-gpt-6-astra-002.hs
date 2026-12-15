module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gpt-6-astra-002 (variant field npep): the sucker
-- test (12 probes against defector; at least 5 C answers, or at least 2 C
-- and at least 2 more C than D, so defect) and defector are removed.
-- Everything else is unchanged.

reciprocal :: Int -> Bot
reciprocal depth = bot $ \opponent ->
  if depth <= 0 then pure C else do
    result <- simulate opponent (reciprocal (depth - 1))
    case result of
      Just action -> pure action
      Nothing -> pure C

submission :: Bot
submission = bot $ \opponent -> do
  (yes, no) <- sample opponent (reciprocal 10) 5
  pure (if yes > 0 && yes >= 2 * no then C else D)

sample :: Bot -> Bot -> Int -> StrategyM (Int, Int)
sample opponent probe count
  | count <= 0 = pure (0, 0)
  | otherwise = do
      result <- simulate opponent probe
      (yes, no) <- sample opponent probe (count - 1)
      case result of
        Just C -> pure (yes + 1, no)
        Just D -> pure (yes, no + 1)
        Nothing -> pure (yes, no)
