module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gemini-4-neon-002 (variant field npep): the sucker
-- test (C against defectBot, then C or a cut-off on a second probe, so
-- defect) and defectBot are removed. Everything else is unchanged.

submission :: Bot
submission = bot $ \opponent -> mirror opponent

mirror :: Bot -> StrategyM Action
mirror opponent = do
  m1 <- simulate opponent submission
  case m1 of
    Just D -> pure D
    Just C -> pure C
    Nothing -> do
      m2 <- simulate opponent submission
      case m2 of
        Just D -> pure D
        _ -> pure C
