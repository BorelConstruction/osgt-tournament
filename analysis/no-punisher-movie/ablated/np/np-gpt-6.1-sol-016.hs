module Submission (submission) where

import GameAPI

-- Ablation copy of np-gpt-6.1-sol-016 (variant field np): the sucker test
-- (`probe`: 3 C answers against defector within 5 tries and no D, so defect)
-- and defector are removed. Everything else is unchanged.

reciprocal :: Bot
reciprocal = bot $ \opponent -> do
  result <- simulate opponent reciprocal
  pure $ case result of
    Just a -> a
    Nothing -> C

submission :: Bot
submission = bot $ \opponent -> do
  friendly <- respond opponent 3
  case friendly of
    D -> pure D
    C -> do
      response <- simulate opponent submission
      pure $ case response of
        Just a -> a
        Nothing -> C

respond :: Bot -> Int -> StrategyM Action
respond _ 0 = pure C
respond opponent remaining = do
  response <- simulate opponent reciprocal
  case response of
    Just a -> pure a
    Nothing -> respond opponent (remaining - 1)
