module Submission (submission) where

import GameAPI

-- Ablation copy of np-claude-sonnet-5-5-007 (variant field np): the sucker
-- test (up to 2 probes against defectB, each with 1 retry; 2 C answers in a
-- row, so defect) and defectB are removed, so submission goes straight to
-- mirror. Everything else is unchanged.

retry :: Int -> StrategyM (Maybe Action) -> StrategyM (Maybe Action)
retry n act = do
  r <- act
  case r of
    Nothing | n > 0 -> retry (n - 1) act
    _ -> pure r

submission :: Bot
submission = bot $ \opp -> mirror opp

mirror :: Bot -> StrategyM Action
mirror opp = do
  s <- retry 1 (simulate opp submission)
  case s of
    Just D -> pure D
    _ -> pure C
