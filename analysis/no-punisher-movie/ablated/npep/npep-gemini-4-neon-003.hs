module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gemini-4-neon-003 (variant field npep): the sucker
-- test (two C answers against defectBot, so defect) and defectBot are
-- removed. Everything else is unchanged.

fairBot :: Bot
fairBot = bot $ \opp -> do
  r <- simulate opp fairBot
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
