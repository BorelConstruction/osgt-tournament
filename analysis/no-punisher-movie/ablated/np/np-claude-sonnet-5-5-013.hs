module Submission (submission) where

import GameAPI

-- Ablation copy of np-claude-sonnet-5-5-013 (variant field np): the sucker
-- test (`chk`: up to 3 probes against dBot, each with up to 4 tries; 3 C
-- answers in a row, so defect) and dBot are removed. Everything else is
-- unchanged.

retry :: Int -> StrategyM (Maybe Action) -> StrategyM (Maybe Action)
retry n act = do
  r <- act
  case r of
    Just _ -> pure r
    Nothing -> if n <= 1 then pure Nothing else retry (n - 1) act

submission :: Bot
submission = bot $ \opp -> do
  s <- retry 3 (simulate opp submission)
  case s of
    Just D -> pure D
    _ -> pure C
