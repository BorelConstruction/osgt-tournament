module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gpt-6.1-sol-011 (variant field npep): the sucker
-- test (`screen`: 2 C answers against defector within 3 tries and no D, so
-- defect), screen and defector are removed. Everything else is unchanged.

cooperator :: Bot
cooperator = bot (\_ -> pure C)

submission :: Bot
submission = bot $ \opponent -> do
  result <- simulate opponent submission
  case result of
    Just a -> pure a
    Nothing -> do
      friendly <- simulate opponent cooperator
      pure $ case friendly of
        Just D -> D
        _ -> C
