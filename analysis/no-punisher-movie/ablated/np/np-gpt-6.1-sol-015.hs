module Submission (submission) where

import GameAPI

-- Ablation copy of np-gpt-6.1-sol-015 (variant field np): the sucker test (two
-- C answers against defector, each probe retried once after a cut-off, so
-- defect) and defector are removed. Everything else is unchanged.

cooperator :: Bot
cooperator = bot (\_ -> pure C)

probe :: Int -> Bot -> Bot -> StrategyM (Maybe Action)
probe n opponent reference = do
  result <- simulate opponent reference
  case result of
    Nothing | n > 1 -> probe (n - 1) opponent reference
    _ -> pure result

reciprocal :: Bot
reciprocal = bot $ \opponent -> do
  result <- probe 3 opponent reciprocal
  pure (case result of
    Just C -> C
    _ -> D)

reciprocalCheck :: Bot -> StrategyM Action
reciprocalCheck opponent = do
  first <- probe 2 opponent reciprocal
  case first of
    Just C -> do
      second <- probe 2 opponent reciprocal
      pure (if second == Just D then D else C)
    _ -> pure D

submission :: Bot
submission = bot $ \opponent -> do
  againstC <- probe 2 opponent cooperator
  case againstC of
    Just C -> do
      confirmation <- probe 2 opponent cooperator
      if confirmation == Just D
        then reciprocalCheck opponent
        else pure C
    _ -> reciprocalCheck opponent
