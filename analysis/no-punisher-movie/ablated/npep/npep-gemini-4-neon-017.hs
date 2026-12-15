module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gemini-4-neon-017 (variant field npep): the sucker
-- test (C against defectBot, then C or a cut-off on a second probe, so
-- defect) and defectBot are removed. Everything else is unchanged.

submission :: Bot
submission = bot $ \opponent -> mirror opponent

mirror :: Bot -> StrategyM Action
mirror opponent = do
  r <- simulate opponent submission
  case r of
    Nothing -> pure C
    Just a -> pure a
