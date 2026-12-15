module Submission (submission) where

import GameAPI

-- Ablation copy of np-claude-sonnet-5-5-008 (variant field np): the sucker
-- test (2 probes against dbot, a third if either is cut off; at least 2
-- answers, all C, so defect) and dbot are removed. Everything else is
-- unchanged.

submission :: Bot
submission = bot $ \opp -> do
  s1 <- simulate opp submission
  s <- case s1 of
         Nothing -> simulate opp submission
         _ -> pure s1
  case s of
    Nothing -> pure C
    Just x -> pure x
