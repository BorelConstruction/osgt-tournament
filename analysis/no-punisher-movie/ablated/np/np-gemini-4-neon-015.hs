module Submission (submission) where

import GameAPI

-- Ablation copy of np-gemini-4-neon-015 (variant field np): the sucker test
-- (C against defectBot, then C or a cut-off on a second probe, so defect) and
-- defectBot are removed. Everything else is unchanged.

submission :: Bot
submission = bot $ \opponent -> mirror opponent

mirror :: Bot -> StrategyM Action
mirror opponent = do
  res <- simulate opponent submission
  case res of
    Just D -> pure D
    _ -> pure C
