module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gemini-4-neon-015 (variant field npep): the sucker
-- test (C against defectBot, then C or a cut-off on a second probe, so
-- defect) and defectBot are removed, so strategy goes straight to mirror.
-- strategy also defines the counter copy submissionNoRetry (strategy False),
-- so the copy loses the test too. Everything else is unchanged.

submission :: Bot
submission = bot (strategy True)

submissionNoRetry :: Bot
submissionNoRetry = bot (strategy False)

strategy :: Bool -> Bot -> StrategyM Action
strategy canRetry opponent = mirror canRetry opponent

mirror :: Bool -> Bot -> StrategyM Action
mirror canRetry opponent = do
  rSelf <- simulate opponent (if canRetry then submission else submissionNoRetry)
  case rSelf of
    Just action -> pure action
    Nothing ->
      if canRetry
        then mirror False opponent
        else pure C
