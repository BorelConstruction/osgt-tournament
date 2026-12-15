module Submission (submission) where

import GameAPI

-- Ablation copy of np-claude-opus-5-5-013 (variant field np): the sucker test
-- (`probeCoop`: 5 probes against defector, no D and at least one C, so
-- defect) and defector are removed. Everything else is unchanged.

submission :: Bot
submission = bot $ \opp -> do
  r <- simulate opp submission
  r' <- case r of
    Nothing -> simulate opp submission
    _ -> pure r
  case r' of
    Just D -> pure D
    _ -> pure C
