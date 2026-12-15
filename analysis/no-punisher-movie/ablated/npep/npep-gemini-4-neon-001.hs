module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gemini-4-neon-001 (variant field npep): the sucker
-- test (`checkExploitable`: 2 C answers against defectBot within 3 tries and
-- no D, so defect), checkExploitable and defectBot are removed. Everything
-- else is unchanged.

submission :: Bot
submission = bot $ \opponent -> mirror opponent

mirror :: Bot -> StrategyM Action
mirror opponent = do
  reply <- simulate opponent submission
  case reply of
    Nothing -> pure C
    Just action -> pure action
