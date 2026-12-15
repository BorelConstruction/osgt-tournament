module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gpt-6-astra-014 (variant field npep): both
-- exploitation tests are removed, with the probes against defector that only
-- they used: the sucker test (up to 5 answers against defector in 8 tries,
-- at least one and all C, so defect) and the responsiveness test (the
-- opponent cooperates with reciprocal 16 less than 25 points more often than
-- with defector, so defect). defector is removed too. Everything else is
-- unchanged.

ordinary :: Bot
ordinary = bot $ \opponent -> do
  result <- simulate opponent ordinary
  pure $ case result of
    Just action -> action
    Nothing -> C

reciprocal :: Int -> Bot
reciprocal depth
  | depth <= 0 = ordinary
  | otherwise = bot $ \opponent -> mirror opponent (reciprocal (depth - 1)) 3

mirror :: Bot -> Bot -> Int -> StrategyM Action
mirror opponent proxy attempts = do
  result <- simulate opponent proxy
  case result of
    Just action -> pure action
    Nothing -> if attempts > 1 then mirror opponent proxy (attempts - 1) else pure C

submission :: Bot
submission = bot $ \opponent -> do
  (rc, rn) <- sample opponent (reciprocal 16) 10 7
  if rn == 0
    then pure D
    else if rc * 4 >= rn * 3
      then pure C
      else pure D

sample :: Bot -> Bot -> Int -> Int -> StrategyM (Int, Int)
sample opponent proxy attempts wanted
  | attempts <= 0 || wanted <= 0 = pure (0, 0)
  | otherwise = do
      result <- simulate opponent proxy
      case result of
        Nothing -> sample opponent proxy (attempts - 1) wanted
        Just action -> do
          (cs, ns) <- sample opponent proxy (attempts - 1) (wanted - 1)
          pure (cs + if action == C then 1 else 0, ns + 1)
