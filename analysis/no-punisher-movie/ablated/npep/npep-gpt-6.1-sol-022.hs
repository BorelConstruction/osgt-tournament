module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gpt-6.1-sol-022 (variant field npep): the sucker
-- test (`punishes`: no D answer against defector in 4 tries, so the opponent
-- is not conditional and we defect; this also defected when all 4 were cut
-- off), punishes and defector are removed. Everything else is unchanged.

reciprocal :: Bot
reciprocal = bot $ \opponent -> do
  answer <- simulate opponent reciprocal
  pure $ case answer of
    Just action -> action
    Nothing -> C

accepts :: Int -> Int -> Int -> Bot -> StrategyM Bool
accepts n successes failures opponent
  | successes >= 5 = pure True
  | failures >= 2 || n <= 0 = pure False
  | otherwise = do
      answer <- simulate opponent reciprocal
      case answer of
        Just C -> accepts (n - 1) (successes + 1) failures opponent
        Just D -> accepts (n - 1) successes (failures + 1) opponent
        Nothing -> accepts (n - 1) successes failures opponent

submission :: Bot
submission = bot $ \opponent -> do
  friendly <- accepts 12 0 0 opponent
  pure (if friendly then C else D)
