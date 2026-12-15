module Submission (submission) where

import GameAPI

-- Ablation copy of np-gemini-4-neon-004 (variant field np): the sucker test
-- (C against defectBot, then C or a cut-off on a second probe, so defect) and
-- defectBot are removed. Everything else is unchanged.

submission :: Bot
submission = bot $ \opponent -> mirror opponent
  where
    mirror opp = do
      vsSelf <- simulate opp submission
      case vsSelf of
        Just action -> pure action
        Nothing -> pure C
