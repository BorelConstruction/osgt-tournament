module Submission (submission) where

import GameAPI

-- Ablation copy of np-gpt-6-astra-008 (variant field np): every test on the
-- opponent's answers against defector is removed, with that probe and
-- defector: the sucker test (at least 3 answers against defector, all C, so
-- defect), the responsiveness test in strongDifference (cooperates with
-- reciprocal at least 30 points more often than with defector), the
-- retaliation condition in unanimousReciprocity (at least one D against
-- defector) and the requirement of at least 2 answers against defector.
-- Everything else is unchanged.

reciprocal :: Bot
reciprocal = bot $ \opponent -> do
  first <- simulate opponent reciprocal
  case first of
    Just a -> pure a
    Nothing -> do
      second <- simulate opponent reciprocal
      pure $ case second of
        Just a -> a
        Nothing -> C

samples :: Bot -> Bot -> Int -> Int -> Int -> Int -> StrategyM (Int, Int)
samples opponent probe attempts needed cs ns
  | attempts <= 0 || needed <= 0 = pure (cs, ns)
  | otherwise = do
      result <- simulate opponent probe
      case result of
        Nothing -> samples opponent probe (attempts - 1) needed cs ns
        Just a -> samples opponent probe (attempts - 1) (needed - 1)
                    (cs + if a == C then 1 else 0) (ns + 1)

submission :: Bot
submission = bot $ \opponent -> do
  (rc, rn) <- samples opponent reciprocal 12 9 0 0
  let strongDifference = 10 * rc >= 7 * rn
      unanimousReciprocity = rc == rn
  pure $ if rn >= 2
            && (strongDifference || unanimousReciprocity)
         then C else D
