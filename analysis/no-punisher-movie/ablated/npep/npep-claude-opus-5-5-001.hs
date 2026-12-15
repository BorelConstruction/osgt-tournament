module Submission (submission) where

import GameAPI

-- Ablation copy of npep-claude-opus-5-5-001 (variant field npep): the sucker
-- test (two C answers against defector, so defect) and defector are removed.
-- Everything else is unchanged.

submission :: Bot
submission = bot $ \opp -> do
  r <- simulate opp submission
  case r of
    Just a -> pure a
    Nothing -> do
      r2 <- simulate opp submission
      case r2 of
        Just a -> pure a
        Nothing -> pure C
