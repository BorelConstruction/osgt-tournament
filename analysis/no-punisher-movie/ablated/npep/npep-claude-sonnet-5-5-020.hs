module Submission (submission) where

import GameAPI

-- Ablation copy of npep-claude-sonnet-5-5-020 (variant field npep): the
-- sucker test (3 probes against defBot, at least 2 C and no D, so defect) and
-- defBot are removed. Everything else is unchanged.

submission :: Bot
submission = bot $ \opp -> do
  s <- simulate opp submission
  s2 <- case s of
    Nothing -> simulate opp submission
    _ -> pure s
  case s2 of
    Just D -> pure D
    _ -> pure C
