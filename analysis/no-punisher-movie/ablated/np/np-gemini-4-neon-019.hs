module Submission (submission) where

import GameAPI

-- Ablation copy of np-gemini-4-neon-019 (variant field np): the sucker test
-- (`isExploitable`: two C answers against defectBot within 3 tries and no D,
-- so defect), isExploitable with its comment and defectBot are removed.
-- Everything else is unchanged.

submission :: Bot
submission = bot $ \opponent -> mirror opponent

mirror :: Bot -> StrategyM Action
mirror opponent = do
  res1 <- simulate opponent submission
  case res1 of
    Just action -> pure action
    Nothing -> do
      roll <- uniform 5
      if roll == 0
        then pure C
        else do
          res2 <- simulate opponent submission
          case res2 of
            Just action -> pure action
            Nothing -> pure C
