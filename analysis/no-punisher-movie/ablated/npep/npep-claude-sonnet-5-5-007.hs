module Submission (submission) where

import GameAPI

-- Ablation copy of npep-claude-sonnet-5-5-007 (variant field npep): the
-- sucker test (2 answers against defB within 5 tries, both C, so defect) and
-- defB are removed. Everything else is unchanged.

collect :: Bot -> Bot -> Int -> Int -> StrategyM [Action]
collect opp me n k
  | n <= 0 || k <= 0 = pure []
  | otherwise = do
      r <- simulate opp me
      case r of
        Nothing -> collect opp me n (k - 1)
        Just a -> do
          rest <- collect opp me (n - 1) (k - 1)
          pure (a : rest)

submission :: Bot
submission = bot $ \opp -> do
  ss <- collect opp submission 1 4
  case ss of
    [C] -> pure C
    _ -> pure D
