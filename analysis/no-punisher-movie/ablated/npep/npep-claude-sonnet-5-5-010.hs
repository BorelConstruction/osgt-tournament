module Submission (submission) where

import GameAPI

-- Ablation copy of npep-claude-sonnet-5-5-010 (variant field npep): the
-- sucker test (the answer against defBot, up to 2 tries, is C, so defect) and
-- defBot are removed. Everything else is unchanged.

sim :: Int -> Bot -> Bot -> StrategyM (Maybe Action)
sim n t c = do
  r <- simulate t c
  case r of
    Nothing | n > 1 -> sim (n - 1) t c
    _ -> pure r

submission :: Bot
submission = bot $ \opp -> do
  r2 <- sim 2 opp submission
  case r2 of
    Just D -> pure D
    _ -> pure C
