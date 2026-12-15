module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gemini-4-neon-009 (variant field npep): the sucker
-- test run after a simulated C (two C answers against defectBot, each probe
-- retried once after a cut-off, so defect) and defectBot are removed.
-- Everything else is unchanged.

simRetry :: Bot -> Bot -> StrategyM (Maybe Action)
simRetry target counterfactual = do
  r1 <- simulate target counterfactual
  case r1 of
    Just a -> pure (Just a)
    Nothing -> simulate target counterfactual

submission :: Bot
submission = bot $ \opponent -> do
  rSelf <- simRetry opponent submission
  case rSelf of
    Just D -> pure D
    Nothing -> pure C
    Just C -> pure C
