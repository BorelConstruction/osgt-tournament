module Submission (submission) where

import GameAPI

-- Ablation copy of np-gemini-4-neon-009 (variant field np): the sucker test
-- (two C answers against defectBot, so defect) and defectBot are removed.
-- Everything else is unchanged.

fairBot :: Bot
fairBot = bot $ \opponent -> do
  reply <- simulate opponent fairBot
  case reply of
    Just D -> pure D
    _ -> pure C

mirror :: Bot -> StrategyM Action
mirror opponent = do
  respToSelf <- simulate opponent submission
  case respToSelf of
    Just D -> pure D
    Just C -> pure C
    Nothing -> do
      respToFair <- simulate opponent fairBot
      case respToFair of
        Just D -> pure D
        _ -> pure C

submission :: Bot
submission = bot $ \opponent -> mirror opponent
