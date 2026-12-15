module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gpt-6.1-sol-015 (variant field npep): the sucker
-- test (`probe`: 3 C answers against defector within 5 tries and no D, so
-- defect), probe and defector are removed. Everything else is unchanged.

reciprocal :: Bot
reciprocal = bot $ \opponent -> do
  response <- simulate opponent reciprocal
  case response of
    Just a -> pure a
    Nothing -> pure C

submission :: Bot
submission = bot $ \opponent -> do
  response <- simulate opponent submission
  case response of
    Just a -> pure a
    Nothing -> do
      fallback <- simulate opponent reciprocal
      pure (if fallback == Just D then D else C)
