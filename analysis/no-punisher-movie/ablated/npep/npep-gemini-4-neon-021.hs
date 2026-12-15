module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gemini-4-neon-021 (variant field npep): the sucker
-- test (two C answers against defectBot, each probe retried once after a
-- cut-off, so defect), probeDefect and defectBot are removed. Everything
-- else is unchanged.

mirror :: Bot -> StrategyM Action
mirror opponent = do
  reply <- simulate opponent submission
  case reply of
    Just D -> pure D
    _ -> pure C

submission :: Bot
submission = bot $ \opponent -> mirror opponent
