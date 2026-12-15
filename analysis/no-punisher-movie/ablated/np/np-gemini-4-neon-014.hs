module Submission (submission) where

import GameAPI

-- Ablation copy of np-gemini-4-neon-014 (variant field np): the sucker test
-- (C against defectBot, then C on a second probe or D on the second and C on
-- a third, so defect; each probe retried once after a cut-off),
-- simRetryOnce and defectBot are removed. Everything else is unchanged.

submission :: Bot
submission = bot $ \opponent -> mirrorWithRetry opponent

mirrorWithRetry :: Bot -> StrategyM Action
mirrorWithRetry opponent = do
  m1 <- simulate opponent submission
  case m1 of
    Just action -> pure action
    Nothing -> do
      m2 <- simulate opponent submissionNoRetry
      case m2 of
        Just action -> pure action
        Nothing -> pure C

submissionNoRetry :: Bot
submissionNoRetry = bot $ \opponent -> do
  m <- simulate opponent submissionNoRetry
  case m of
    Just D -> pure D
    _ -> pure C
