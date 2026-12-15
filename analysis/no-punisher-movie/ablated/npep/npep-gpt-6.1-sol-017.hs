module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gpt-6.1-sol-017 (variant field npep): the sucker
-- test (`generosity`: 3 C answers against defector within 5 tries and no D,
-- so defect), generosity and defector are removed. Everything else is
-- unchanged.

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
      backup <- simulate opponent reciprocal
      case backup of
        Just a -> pure a
        Nothing -> pure C
