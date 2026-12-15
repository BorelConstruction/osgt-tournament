module Submission (submission) where

import GameAPI

-- Ablation copy of npep-claude-sonnet-5-5-011 (variant field npep): the
-- sucker test (one probe against defBot answers C, so defect) and defBot are
-- removed. Everything else is unchanged.

submission :: Bot
submission = bot $ \opp -> do
  s <- simulate opp submission
  case s of
    Just D -> pure D
    _ -> pure C
