module Submission (submission) where

import GameAPI

-- Ablation copy of np-gemini-4-neon-001 (variant field np): the sucker test
-- (C against defectBot, then C or a cut-off on a second probe, so defect) and
-- defectBot are removed. Everything else is unchanged.

fairSelf :: Bot
fairSelf = bot $ \opponent -> do
  m <- simulate opponent fairSelf
  case m of
    Just action -> pure action
    Nothing -> pure C

mirrorWithRetry :: Bot -> StrategyM Action
mirrorWithRetry opponent = do
  m1 <- simulate opponent fairSelf
  case m1 of
    Just action -> pure action
    Nothing -> do
      m2 <- simulate opponent fairSelf
      case m2 of
        Just action -> pure action
        Nothing -> pure C

submission :: Bot
submission = bot $ \opponent -> mirrorWithRetry opponent
