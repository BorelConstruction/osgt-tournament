module Submission (submission) where

import GameAPI

-- Ablation copy of np-gpt-6-astra-007 (variant field np): the sucker test
-- (fewer than 2 D answers against defector, so defect) and reciprocal's
-- responsiveness test responds (the opponent cooperates with the partner at
-- least 35 points more often than with defector) are removed, with the
-- probe against defector (cold), reciprocal's cold argument and defector.
-- Everything else is unchanged.

cooperator :: Bot
cooperator = bot (\_ -> pure C)

-- Retrying missing observations makes this probe reliably punish defectors.
-- Its counterfactual depth is bounded even when simulations rarely stop.
mirror :: Int -> Bot
mirror depth
  | depth <= 0 = cooperator
  | otherwise = bot $ \opponent -> do
      first <- simulate opponent (mirror (depth - 1))
      case first of
        Just action -> pure action
        Nothing -> do
          second <- simulate opponent (mirror (depth - 1))
          pure $ case second of
            Just action -> action
            Nothing -> C

sample :: Int -> Int -> Bot -> Bot -> Int -> Int -> StrategyM (Int, Int)
sample remaining wanted opponent probe cs ds
  | remaining <= 0 || cs + ds >= wanted = pure (cs, ds)
  | otherwise = do
      answer <- simulate opponent probe
      case answer of
        Nothing -> sample (remaining - 1) wanted opponent probe cs ds
        Just C -> sample (remaining - 1) wanted opponent probe (cs + 1) ds
        Just D -> sample (remaining - 1) wanted opponent probe cs (ds + 1)

reciprocal :: Int -> (Int, Int) -> Bool
reciprocal threshold (warmC, warmD) =
  let warmN = warmC + warmD
      friendly = 20 * warmC >= threshold * warmN
  in warmN >= 3 && friendly

submission :: Bot
submission = bot $ \opponent -> do
  kind <- sample 10 6 opponent cooperator 0 0
  if reciprocal 13 kind
    then pure C
    else do
      warm <- sample 10 6 opponent (mirror 16) 0 0
      pure $ if reciprocal 11 warm then C else D
