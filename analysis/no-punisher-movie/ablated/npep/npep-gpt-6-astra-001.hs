module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gpt-6-astra-001 (variant field npep): the sucker test
-- (`punishes`: no D answer in 5 simulations against defector, so defect),
-- punishes and defector are removed, so submission starts with the rewards
-- test against reciprocal 24. Everything else is unchanged.

cooperator :: Bot
cooperator = bot (\_ -> pure C)

probe :: Int -> Bot -> Bot -> StrategyM (Maybe Action)
probe n target partner = do
  result <- simulate target partner
  case result of
    Nothing | n > 1 -> probe (n - 1) target partner
    _ -> pure result

reciprocal :: Int -> Bot
reciprocal n
  | n <= 0 = cooperator
  | otherwise = bot $ \opponent -> do
      result <- probe 3 opponent (reciprocal (n - 1))
      case result of
        Just action -> pure action
        Nothing -> pure C

rewards :: Int -> Int -> Bot -> Bot -> StrategyM Bool
rewards n cs opponent partner
  | cs >= 5 = pure True
  | n <= 0 = pure False
  | otherwise = do
      result <- simulate opponent partner
      case result of
        Just C -> rewards (n - 1) (cs + 1) opponent partner
        Just D -> pure False
        Nothing -> rewards (n - 1) cs opponent partner

submission :: Bot
submission = bot $ \opponent -> do
  reciprocalOK <- rewards 12 0 opponent (reciprocal 24)
  if reciprocalOK
    then pure C
    else do
      friendlyOK <- rewards 12 0 opponent cooperator
      pure (if friendlyOK then C else D)
