module Submission (submission) where

import GameAPI

-- Ablation copy of np-gemini-4-neon-005 (variant field np): the sucker test
-- (two C answers against defectBot, each probe retried once after a cut-off,
-- so defect) and defectBot are removed. simRetry stays, since safeFairBot
-- uses it. Everything else is unchanged.

simRetry :: Bot -> Bot -> StrategyM (Maybe Action)
simRetry target opp = do
  r <- simulate target opp
  case r of
    Nothing -> simulate target opp
    justAct -> pure justAct

safeFairBot :: Bot
safeFairBot = bot $ \opponent -> do
  r <- simRetry opponent safeFairBot
  case r of
    Just D -> pure D
    _ -> pure C

submission :: Bot
submission = bot $ \opponent -> mirror opponent
  where
    mirror opponent = do
      r <- simulate opponent submission
      case r of
        Just D -> pure D
        Just C -> pure C
        Nothing -> do
          rf <- simulate opponent safeFairBot
          case rf of
            Just D -> pure D
            _ -> pure C
