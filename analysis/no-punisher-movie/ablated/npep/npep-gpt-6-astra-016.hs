module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gpt-6-astra-016 (variant field npep): the
-- exploitation tests are removed, with both rounds of probes against
-- defector (6, then 4) that only they used: the first sucker test (C in at
-- least half of the answers against defector, so defect) and the final test
-- (C only if the answers against defector exist, are less than 45% C, and
-- the opponent cooperates with reference 2 at least 35 points more often
-- than with defector). The screen against reference 2 is kept, and an
-- opponent that passes it now gets C. defector is removed. Everything else
-- is unchanged.

mirror :: Bot
mirror = bot $ \opponent -> do
  result <- simulate opponent mirror
  pure $ case result of
    Just action -> action
    Nothing -> C

reference :: Int -> Bot
reference depth
  | depth <= 0 = mirror
  | otherwise = bot $ \opponent -> do
      result <- simulate opponent (reference (depth - 1))
      case result of
        Just action -> pure action
        Nothing -> do
          again <- simulate opponent (reference (depth - 1))
          pure $ case again of
            Just action -> action
            Nothing -> C

probe :: Int -> Bot -> Bot -> StrategyM (Int, Int)
probe count opponent partner = go count 0 0
  where
    go remaining cs total
      | remaining <= 0 = pure (cs, total)
      | otherwise = do
          result <- simulate opponent partner
          case result of
            Nothing -> go (remaining - 1) cs total
            Just C -> go (remaining - 1) (cs + 1) (total + 1)
            Just D -> go (remaining - 1) cs (total + 1)

submission :: Bot
submission = bot $ \opponent -> do
  (rc, rn) <- probe 6 opponent (reference 2)
  if rn == 0 || 10 * rc < 7 * rn
    then pure D
    else pure C
