module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gemini-4-neon-010 (variant field npep): the sucker
-- test (one C answer against defectBot, so defect) and defectBot are removed.
-- Everything else is unchanged.

fairSelf :: Bot
fairSelf = bot $ \opponent -> do
  simulatedAction <- simulate opponent fairSelf
  case simulatedAction of
    Nothing -> pure C
    Just action -> pure action

submission :: Bot
submission = bot $ \opponent -> do
  firstTry <- simulate opponent fairSelf
  case firstTry of
    Just action -> pure action
    Nothing -> do
      secondTry <- simulate opponent fairSelf
      case secondTry of
        Just action -> pure action
        Nothing -> pure C
