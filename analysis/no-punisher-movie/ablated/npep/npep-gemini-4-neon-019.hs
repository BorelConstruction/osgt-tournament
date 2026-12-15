module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gemini-4-neon-019 (variant field npep): the sucker
-- test (C against defectBot, then C or a cut-off on a second probe, so
-- defect) and defectBot are removed. Everything else is unchanged.

fairBot :: Bot
fairBot = bot $ \opponent -> do
  m <- simulate opponent fairBot
  case m of
    Just D -> pure D
    _ -> pure C

submission :: Bot
submission = bot $ \opponent -> mirror opponent

mirror :: Bot -> StrategyM Action
mirror opponent = do
  m <- simulate opponent submission
  case m of
    Just D -> pure D
    Just C -> pure C
    Nothing -> do
      f <- simulate opponent fairBot
      case f of
        Just D -> pure D
        _ -> pure C
