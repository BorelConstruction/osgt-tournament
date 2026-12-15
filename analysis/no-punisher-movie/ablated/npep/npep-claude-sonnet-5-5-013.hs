module Submission (submission) where

import GameAPI

-- Ablation copy of npep-claude-sonnet-5-5-013 (variant field npep): the
-- sucker test (at least 3 C in 5 probes against defectB, so defect) and
-- defectB are removed. Everything else is unchanged.

submission :: Bot
submission = bot $ \opp -> do
  r <- simulate opp submission
  r2 <- case r of
          Nothing -> simulate opp submission
          _ -> pure r
  case r2 of
    Just D -> pure D
    _ -> pure C
