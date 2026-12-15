module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gemini-4-neon-016 (variant field npep): the sucker
-- test (C against defectBot, then C or a cut-off on a second probe, so
-- defect) and defectBot are removed. Everything else is unchanged.

fairBot :: Bot
fairBot = bot $ \opponent -> do
  r <- simulate opponent fairBot
  case r of
    Just D -> pure D
    _ -> pure C

submission :: Bot
submission = bot $ \opponent -> mirror opponent

mirror :: Bot -> StrategyM Action
mirror opponent = do
  vsSelf <- simulate opponent submission
  case vsSelf of
    Just D -> pure D
    Just C -> pure C
    Nothing -> do
      vsFair <- simulate opponent fairBot
      case vsFair of
        Just D -> pure D
        _ -> pure C
