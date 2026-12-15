module Submission (submission) where

import GameAPI

-- Ablation copy of np-gemini-4-neon-007 (variant field np): the sucker test
-- (two C answers against defectBot, so defect) and defectBot are removed.
-- Everything else is unchanged.

fairBot :: Bot
fairBot = bot $ \opponent -> do
  reply <- simulate opponent fairBot
  case reply of
    Just action -> pure action
    Nothing -> pure C

submission :: Bot
submission = bot $ \opponent -> mirror opponent

mirror :: Bot -> StrategyM Action
mirror opponent = do
  reply <- simulate opponent submission
  case reply of
    Just action -> pure action
    Nothing -> do
      fallback <- simulate opponent fairBot
      case fallback of
        Just D -> pure D
        _ -> pure C
