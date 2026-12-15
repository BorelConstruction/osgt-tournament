module Submission (submission) where

import GameAPI

-- Ablation copy of np-claude-sonnet-5-5-019 (variant field np): the sucker
-- test (5 probes against defectB; at least one C and no D, or at least 3 C,
-- so defect), samples and defectB are removed. Everything else is unchanged.

tryMe :: Int -> Bot -> StrategyM (Maybe Action)
tryMe n opp
  | n <= 0 = pure Nothing
  | otherwise = do
      s <- simulate opp submission
      case s of
        Nothing -> tryMe (n - 1) opp
        j -> pure j

submission :: Bot
submission = bot $ \opp -> do
  s <- tryMe 3 opp
  case s of
    Just D -> pure D
    _ -> pure C
