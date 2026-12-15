module Submission (submission) where

import GameAPI

-- Ablation copy of np-claude-sonnet-5-5-018 (variant field np): the sucker
-- test (when the mirror does not answer D: 3 answers against defBot within 5
-- tries, all C, so defect), collect and defBot are removed. Everything else
-- is unchanged.

-- retry a simulation up to n times until it returns a result
retrySim :: Int -> Bot -> Bot -> StrategyM (Maybe Action)
retrySim n t c
  | n <= 0 = pure Nothing
  | otherwise = do
      r <- simulate t c
      case r of
        Nothing -> retrySim (n - 1) t c
        j -> pure j

submission :: Bot
submission = bot (\opp -> do
  r <- retrySim 4 opp submission
  case r of
    Just D -> pure D
    _ -> pure C)
