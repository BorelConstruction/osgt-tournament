module Submission (submission) where

import GameAPI

-- Ablation copy of np-claude-sonnet-5-5-020 (variant field np): the sucker
-- test (up to 2 probes against defectB; 2 C answers in a row, so defect) and
-- defectB are removed. Everything else is unchanged.

retry :: Int -> Bot -> Bot -> StrategyM (Maybe Action)
retry 0 _ _ = pure Nothing
retry n t c = do
  r <- simulate t c
  case r of
    Nothing -> retry (n - 1) t c
    j -> pure j

submission :: Bot
submission = bot $ \opp -> do
  s <- retry 3 opp submission
  case s of
    Nothing -> pure C
    Just a -> pure a
