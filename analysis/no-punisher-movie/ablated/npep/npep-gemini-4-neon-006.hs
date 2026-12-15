module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gemini-4-neon-006 (variant field npep): the sucker
-- test (C against defectBot, then C or a cut-off on a second probe, so
-- defect) and defectBot are removed. Everything else is unchanged.

simpleFairBot :: Bot
simpleFairBot = bot $ \opponent -> do
  reply <- simulate opponent simpleFairBot
  case reply of
    Nothing -> pure C
    Just action -> pure action

mirrorSelf :: Bot -> StrategyM Action
mirrorSelf opponent = do
  reply <- simulate opponent submission
  case reply of
    Just action -> pure action
    Nothing -> do
      fallback <- simulate opponent simpleFairBot
      case fallback of
        Just D -> pure D
        _ -> pure C

submission :: Bot
submission = bot $ \opponent -> mirrorSelf opponent
