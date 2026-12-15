module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gemini-4-neon-011 (variant field npep): the sucker
-- test (C against defectBot, then C or a cut-off on a second probe, so
-- defect) and defectBot are removed. Everything else is unchanged.

submission :: Bot
submission = bot $ \opponent -> mirror opponent

mirror :: Bot -> StrategyM Action
mirror opponent = do
  againstSelf <- simulate opponent submission
  case againstSelf of
    Just D -> pure D
    _ -> pure C
