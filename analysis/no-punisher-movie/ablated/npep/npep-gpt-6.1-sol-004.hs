module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gpt-6.1-sol-004 (variant field npep): the sucker
-- test in screen (`resists`: no D answer in 3 probes against alwaysD, so
-- defect), resists and alwaysD are removed. screen also defines the counter
-- copy screeningBot, so the copy loses the test too. Everything else is
-- unchanged.

reciprocal :: Bot
reciprocal = bot $ \opponent -> do
  answer <- simulate opponent reciprocal
  pure $ case answer of
    Just a -> a
    Nothing -> C

welcomes :: Int -> Bot -> StrategyM Bool
welcomes attempts opponent
  | attempts <= 0 = pure False
  | otherwise = do
      answer <- simulate opponent reciprocal
      case answer of
        Just C -> pure True
        Just D -> pure False
        Nothing -> welcomes (attempts - 1) opponent

screen :: Bot -> StrategyM Action
screen opponent = do
  friendly <- welcomes 3 opponent
  pure (if friendly then C else D)

screeningBot :: Bot
screeningBot = bot screen

submission :: Bot
submission = bot $ \opponent -> do
  preliminary <- screen opponent
  if preliminary == D
    then pure D
    else do
      verification <- simulate opponent screeningBot
      pure (if verification == Just C then C else D)
