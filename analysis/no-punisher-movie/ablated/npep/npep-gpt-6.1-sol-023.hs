module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gpt-6.1-sol-023 (variant field npep): the sucker
-- test run on friendly opponents (`checkConditional`: no D answer in 4
-- probes against defector, so defect), checkConditional and defector are
-- removed, so a friendly opponent gets C. Everything else is unchanged.

cooperator :: Bot
cooperator = bot (\_ -> pure C)

reciprocal :: Bot
reciprocal = bot $ \opponent -> do
  response <- simulate opponent reciprocal
  pure (case response of
    Just D -> D
    _ -> C)

submission :: Bot
submission = bot $ \opponent -> do
  friendly <- checkFriendly opponent 4 False
  if friendly
    then pure C
    else do
      strategic <- checkStrategic opponent 3 2
      if not strategic then pure D else do
        response <- simulate opponent submission
        pure (case response of
          Just D -> D
          _ -> C)

checkFriendly :: Bot -> Int -> Bool -> StrategyM Bool
checkFriendly _ 0 seen = pure seen
checkFriendly opponent n seen = do
  response <- simulate opponent cooperator
  case response of
    Just D -> pure False
    Just C -> checkFriendly opponent (n - 1) True
    Nothing -> checkFriendly opponent (n - 1) seen

checkStrategic :: Bot -> Int -> Int -> StrategyM Bool
checkStrategic _ _ 0 = pure True
checkStrategic _ 0 _ = pure False
checkStrategic opponent n needed
  | needed > n = pure False
  | otherwise = do
      response <- simulate opponent reciprocal
      checkStrategic opponent (n - 1)
        (if response == Just C then needed - 1 else needed)
