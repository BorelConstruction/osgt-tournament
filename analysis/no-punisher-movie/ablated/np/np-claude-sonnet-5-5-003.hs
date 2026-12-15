module Submission (submission) where

import GameAPI

-- Ablation copy of np-claude-sonnet-5-5-003 (variant field np): the sucker
-- test (one probe against dBot answers C, so defect) and dBot are removed.
-- Everything else is unchanged.

submission :: Bot
submission = bot $ \opp -> do
  s <- simulate opp submission
  case s of
    Nothing -> pure C
    Just a -> pure a
