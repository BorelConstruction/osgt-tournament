module Submission (submission) where

import GameAPI

-- Ablation copy of np-gpt-6-astra-001 (variant field np): every test on the
-- opponent's answers against alwaysD is removed, with that probe and
-- alwaysD: the sucker test (at least 75% C answers against alwaysD, or no
-- answer, so defect), the retaliation conditions in reliable (defects
-- against alwaysD more than half the time) and selective (at least 75% of
-- the time), and the responsiveness test contrast (cooperates with
-- reciprocal at least 35 points more often than with alwaysD). Everything
-- else is unchanged.

-- A bounded reciprocal partner; missing calls are retried once.
reciprocal :: Int -> Bot
reciprocal n = bot $ \opponent ->
  if n <= 0 then pure C else do
    first <- simulate opponent (reciprocal (n - 1))
    case first of
      Just a -> pure a
      Nothing -> do
        second <- simulate opponent (reciprocal (n - 1))
        pure $ case second of
          Just a -> a
          Nothing -> C

-- Count only observed actions, with caps on both successes and attempts.
sample :: Bot -> Bot -> Int -> Int -> Int -> Int -> StrategyM (Int, Int)
sample opponent partner remaining attempts cooperations observations
  | remaining <= 0 || attempts <= 0 = pure (cooperations, observations)
  | otherwise = do
      result <- simulate opponent partner
      case result of
        Nothing -> sample opponent partner remaining (attempts - 1) cooperations observations
        Just a -> sample opponent partner (remaining - 1) (attempts - 1)
                    (cooperations + if a == C then 1 else 0) (observations + 1)

submission :: Bot
submission = bot $ \opponent -> do
  (rc, rn) <- sample opponent (reciprocal 6) 6 11 0 0
  let reliable = 5 * rc >= 4 * rn || rc == rn
      selective = 2 * rc >= rn
  pure $ if rn > 0 && (reliable || selective) then C else D
