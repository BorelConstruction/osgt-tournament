module Submission (submission) where

import GameAPI

-- Ablation copy of npep-claude-sonnet-5-5-009 (variant field npep): the
-- sucker test (2 answers against defBot within 4 tries, both C, so defect),
-- collect and defBot are removed. Everything else is unchanged.

submission :: Bot
submission = bot $ \opp -> do
  s <- simulate opp submission
  case s of
    Nothing -> pure C
    Just a -> pure a
