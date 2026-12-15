module Submission (submission) where

import GameAPI

-- Ablation copy of npep-claude-sonnet-5-5-019 (variant field npep): the
-- sucker test (exploitable: up to 4 probes against dBot, some C and no D, so
-- defect), exploitable and dBot are removed. Everything else is unchanged.

submission :: Bot
submission = bot $ \opp -> do
  a <- simulate opp submission
  a' <- case a of
    Nothing -> simulate opp submission
    r -> pure r
  case a' of
    Just D -> pure D
    _ -> pure C
