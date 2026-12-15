module Submission (submission) where

import GameAPI

-- Ablation copy of np-gpt-6-astra-016 (variant field np): every test on the
-- opponent's answers against defector is removed, with that probe and
-- defector: the sucker test (at least 4 answers against defector, all C, so
-- defect), the responsiveness test (cooperates with reciprocal more than 50
-- points more often than with defector) and the requirement of at least 3
-- answers against defector. Everything else is unchanged.

reciprocal :: Bot
reciprocal = bot $ \opponent -> do
  answer <- simulate opponent reciprocal
  case answer of
    Just a -> pure a
    Nothing -> pure C

sample :: Int -> Int -> Bot -> Bot -> Int -> Int -> StrategyM (Int, Int)
sample attempts wanted opponent reference cs ns
  | attempts <= 0 || ns >= wanted = pure (cs, ns)
  | otherwise = do
      answer <- simulate opponent reference
      case answer of
        Nothing -> sample (attempts - 1) wanted opponent reference cs ns
        Just a -> sample (attempts - 1) wanted opponent reference (cs + if a == C then 1 else 0) (ns + 1)

submission :: Bot
submission = bot $ \opponent -> do
  (rc, rn) <- sample 18 11 opponent reciprocal 0 0
  if rn >= 3 && 5 * rc >= 3 * rn
    then pure C
    else pure D
