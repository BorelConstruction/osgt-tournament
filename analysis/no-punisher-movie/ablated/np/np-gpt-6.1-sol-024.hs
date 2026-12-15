module Submission (submission) where

import GameAPI

-- Ablation copy of np-gpt-6.1-sol-024 (variant field np): the sucker test
-- (`resists`: no D against defector in 6 probes, cut-offs included, so
-- defect), resists and defector are removed. Everything else is unchanged.

cooperator :: Bot
cooperator = bot (\_ -> pure C)

reciprocal :: Bot
reciprocal = bot $ \opponent -> do
  result <- simulate opponent reciprocal
  pure (case result of
    Just D -> D
    _ -> C)

welcomes :: Int -> Int -> Bot -> Bot -> StrategyM Bool
welcomes n observed opponent reference
  | n <= 0 = pure (observed >= 2)
  | otherwise = do
      result <- simulate opponent reference
      case result of
        Just D -> pure False
        Just C -> welcomes (n - 1) (observed + 1) opponent reference
        Nothing -> welcomes (n - 1) observed opponent reference

submission :: Bot
submission = bot $ \opponent -> do
  friendly <- welcomes 6 0 opponent cooperator
  if friendly
    then pure C
    else do
      reciprocalFriendly <- welcomes 3 0 opponent reciprocal
      pure (if reciprocalFriendly then C else D)
