module Submission (submission) where

import GameAPI

-- Ablation copy of np-gemini-4-neon-011 (variant field np): the sucker test
-- (after a C against submission, two C answers against defectBot, each probe
-- tried up to twice through simRetry, so defect) and defectBot are removed,
-- so a C against submission now means C. simRetry stays, since the mirror
-- uses it. Everything else is unchanged.

simRetry :: Int -> Bot -> Bot -> StrategyM (Maybe Action)
simRetry n target counterfactual
  | n <= 0 = pure Nothing
  | otherwise = do
      res <- simulate target counterfactual
      case res of
        Just a -> pure (Just a)
        Nothing -> simRetry (n - 1) target counterfactual

submission :: Bot
submission = bot $ \opponent -> do
  rSelf <- simRetry 2 opponent submission
  case rSelf of
    Just D -> pure D
    Nothing -> pure C
    Just C -> pure C
