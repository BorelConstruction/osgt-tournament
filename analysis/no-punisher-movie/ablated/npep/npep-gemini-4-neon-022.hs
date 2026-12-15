module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gemini-4-neon-022 (variant field npep): the sucker
-- test (`isExploitable`: C against defectBot, then C on a second probe, or a
-- cut-off and C on a third, so defect), isExploitable and defectBot are
-- removed. Everything else is unchanged.

submission :: Bot
submission = bot $ \opponent -> mirrorWithRetry opponent

mirrorWithRetry :: Bot -> StrategyM Action
mirrorWithRetry opponent = do
  r1 <- simulate opponent submission
  case r1 of
    Just D -> pure D
    Just C -> pure C
    Nothing -> do
      r2 <- simulate opponent submission
      case r2 of
        Just D -> pure D
        _ -> pure C
