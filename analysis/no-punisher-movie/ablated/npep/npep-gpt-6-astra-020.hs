module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gpt-6-astra-020 (variant field npep): both
-- exploitation tests are removed, with the probes against defector that only
-- they used: the sucker test (at least 4 answers against defector, all C, so
-- defect) and the responsiveness test (no answer against defector, or the
-- opponent cooperates with reference 3 less than 40 points more often than
-- with defector, so defect). defector is removed too. Everything else is
-- unchanged.

reference :: Int -> Bot
reference depth
  | depth <= 0 = bot (\_ -> pure C)
  | otherwise = bot $ \opponent -> do
      result <- simulate opponent (reference (depth - 1))
      pure $ case result of
        Just a -> a
        Nothing -> C

sample :: Int -> Int -> Bot -> Bot -> StrategyM (Int, Int)
sample attempts needed opponent counterfactual
  | attempts <= 0 || needed <= 0 = pure (0, 0)
  | otherwise = do
      result <- simulate opponent counterfactual
      case result of
        Nothing -> sample (attempts - 1) needed opponent counterfactual
        Just a -> do
          (cs, ns) <- sample (attempts - 1) (needed - 1) opponent counterfactual
          pure (cs + if a == C then 1 else 0, ns + 1)

submission :: Bot
submission = bot $ \opponent -> do
  (rc, rn) <- sample 10 6 opponent (reference 3)
  let cooperative = 4 * rc >= 3 * rn
  pure (if rn > 0 && cooperative then C else D)
