module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gpt-6.1-sol-018 (variant field npep): the sucker
-- test (`probe`: 3 C answers against defector within 6 tries and no D, so
-- defect), probe and defector are removed. Everything else is unchanged.

fair :: Bot
fair = bot $ \opponent -> do
  response <- simulate opponent fair
  pure $ case response of
    Just a -> a
    Nothing -> C

submission :: Bot
submission = bot $ \opponent -> do
  reply <- simulate opponent submission
  case reply of
    Just a -> pure a
    Nothing -> do
      fallback <- simulate opponent fair
      pure $ case fallback of
        Just a -> a
        Nothing -> C
