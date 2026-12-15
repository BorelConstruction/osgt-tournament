module Submission (submission) where

import GameAPI

-- Ablation copy of npep-claude-opus-5-5-015 (variant field npep): the sucker
-- test run after a mirror answer that is not D (`exploitable`: 3 C answers
-- against defector within 5 tries and no D, so defect) and defector are
-- removed. Everything else is unchanged.

submission :: Bot
submission = bot $ \opp -> do
  r0 <- simulate opp submission
  r <- case r0 of
    Nothing -> simulate opp submission
    _ -> pure r0
  case r of
    Just D -> pure D
    _ -> pure C
