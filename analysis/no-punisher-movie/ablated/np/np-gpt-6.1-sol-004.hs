module Submission (submission) where

import GameAPI

-- Ablation copy of np-gpt-6.1-sol-004 (variant field np): the sucker test
-- (`exploitable`: 3 C answers against defector within 5 tries and no D, so
-- defect) and defector are removed. Everything else is unchanged.

offer :: Bot
offer = bot $ \opponent -> do
  answer <- simulate opponent offer
  pure $ case answer of
    Just D -> D
    _ -> C

reciprocal :: Int -> Int -> Int -> Bot -> StrategyM Bool
reciprocal remaining cooperations defections opponent
  | defections >= 2 = pure False
  | cooperations >= 5 = pure True
  | remaining <= 0 = pure False
  | otherwise = do
      answer <- simulate opponent offer
      case answer of
        Just C -> reciprocal (remaining - 1) (cooperations + 1) defections opponent
        Just D -> reciprocal (remaining - 1) cooperations (defections + 1) opponent
        Nothing -> reciprocal (remaining - 1) cooperations defections opponent

submission :: Bot
submission = bot $ \opponent -> do
  willing <- reciprocal 10 0 0 opponent
  pure (if willing then C else D)
