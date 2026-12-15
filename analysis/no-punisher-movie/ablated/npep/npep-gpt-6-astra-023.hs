module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gpt-6-astra-023 (variant field npep): the sucker test
-- (`punishTest` against stone: 4 C answers before 4 D, or after 9 tries no
-- more D than C, so defect), punishTest and stone are removed, so submission
-- goes straight to rewardTest. Everything else is unchanged.

mirror :: Bot
mirror = bot $ \opponent -> do
  result <- simulate opponent mirror
  pure $ case result of
    Just a -> a
    Nothing -> C

submission :: Bot
submission = bot $ \opponent -> do
  reciprocal <- rewardTest opponent 7 0 0
  pure (if reciprocal then C else D)

rewardTest :: Bot -> Int -> Int -> Int -> StrategyM Bool
rewardTest opponent left cs ds
  | ds >= 2 = pure False
  | cs >= 4 = pure True
  | left <= 0 = pure False
  | otherwise = do
      result <- simulate opponent mirror
      case result of
        Nothing -> rewardTest opponent (left - 1) cs ds
        Just C -> rewardTest opponent (left - 1) (cs + 1) ds
        Just D -> rewardTest opponent (left - 1) cs (ds + 1)
