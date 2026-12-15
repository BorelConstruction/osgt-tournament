module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gpt-6.1-sol-002 (variant field npep): the sucker
-- test (`exploitable`: 3 C answers against alwaysD within 4 tries and no D,
-- so defect), exploitable and alwaysD are removed. The `unfriendly` screen
-- against mirror is kept. Everything else is unchanged.

mirror :: Bot
mirror = bot $ \opponent -> do
  result <- simulate opponent mirror
  case result of
    Just action -> pure action
    Nothing -> pure C

unfriendly :: Bot -> Int -> StrategyM Bool
unfriendly _ 0 = pure False
unfriendly opponent remaining = do
  result <- simulate opponent mirror
  case result of
    Just D -> pure True
    _ -> unfriendly opponent (remaining - 1)

submission :: Bot
submission = bot $ \opponent -> do
  hostile <- unfriendly opponent 2
  if hostile
    then pure D
    else do
      response <- simulate opponent submission
      case response of
        Just action -> pure action
        Nothing -> pure C
