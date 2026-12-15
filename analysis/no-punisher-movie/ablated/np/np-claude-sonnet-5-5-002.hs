module Submission (submission) where

import GameAPI

-- Ablation copy of np-claude-sonnet-5-5-002 (variant field np): the sucker
-- test (up to 3 probes against dBot, each with up to 4 tries; 3 C answers in
-- a row, so defect) and dBot are removed. Everything else is unchanged.

tryN :: Int -> StrategyM (Maybe Action) -> StrategyM (Maybe Action)
tryN n act = do
  r <- act
  case r of
    Nothing | n > 1 -> tryN (n - 1) act
    _ -> pure r

submission :: Bot
submission = bot $ \opp -> do
  m <- tryN 3 (simulate opp submission)
  case m of
    Just D -> pure D
    _ -> pure C
