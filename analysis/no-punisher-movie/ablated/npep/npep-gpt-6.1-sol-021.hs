module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gpt-6.1-sol-021 (variant field npep): the sucker
-- test (`screen`: 3 C answers against defector within 5 tries and no D, so
-- defect), screen and defector are removed, so submission goes straight to
-- predict. Everything else is unchanged.

fair :: Bot
fair = bot $ \opponent -> do
  response <- simulate opponent fair
  pure (case response of
    Just action -> action
    Nothing -> C)

predict :: Bot -> Int -> Int -> StrategyM Action
predict opponent remaining needed
  | needed <= 0 = pure C
  | remaining <= 0 = pure C
  | otherwise = do
      answer <- simulate opponent fair
      case answer of
        Just D -> pure D
        Just C -> predict opponent (remaining - 1) (needed - 1)
        Nothing -> predict opponent (remaining - 1) needed

submission :: Bot
submission = bot $ \opponent -> predict opponent 4 2
