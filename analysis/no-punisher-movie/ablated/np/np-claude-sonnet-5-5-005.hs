module Submission (submission) where

import GameAPI

-- Ablation copy of np-claude-sonnet-5-5-005 (variant field np): the sucker
-- test (`allC`: up to 3 probes against defectB, each with up to 3 tries; 3 C
-- answers in a row, so defect), allC and defectB are removed. Everything else
-- is unchanged.

try :: Int -> Bot -> Bot -> StrategyM (Maybe Action)
try n t c = do
  r <- simulate t c
  case r of
    Nothing | n > 1 -> try (n - 1) t c
    _ -> pure r

submission :: Bot
submission = bot $ \opp -> do
  r2 <- try 3 opp submission
  case r2 of
    Just D -> pure D
    _ -> pure C
