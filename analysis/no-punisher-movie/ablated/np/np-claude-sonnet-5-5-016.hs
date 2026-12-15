module Submission (submission) where

import GameAPI

-- Ablation copy of np-claude-sonnet-5-5-016 (variant field np): the sucker
-- test (at least 3 C and no D in 4 probes against dbot, so defect) and the
-- local dbot are removed. Everything else is unchanged.

submission :: Bot
submission = bot $ \opp -> do
  s <- simulate opp submission
  case s of
    Just D -> pure D
    Just C -> pure C
    Nothing -> do
      s2 <- simulate opp submission
      case s2 of
        Just D -> pure D
        _ -> pure C
