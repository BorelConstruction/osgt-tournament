module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gpt-6.1-sol-012 (variant field npep): the sucker
-- test (one C answer against defector, so defect) and defector are removed.
-- The screen against reference is kept. Everything else is unchanged.

reference :: Bot
reference = bot $ \opponent -> do
  response <- simulate opponent reference
  pure $ case response of
    Just a -> a
    Nothing -> C

submission :: Bot
submission = bot $ \opponent -> do
  friendly <- simulate opponent reference
  case friendly of
    Just D -> pure D
    _ -> do
      response <- simulate opponent submission
      pure $ case response of
        Just a -> a
        Nothing -> C
