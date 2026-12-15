module Submission (submission) where

import GameAPI

-- Ablation copy of np-claude-opus-5-5-016 (variant field np): the sucker test
-- (`probeDef`: 6 probes against defector, stopping at the first D; no D and
-- at least 2 C, so defect) and defector are removed. Everything else is
-- unchanged.

-- simple mirror bot used as a probe
fairish :: Bot
fairish = bot $ \opp -> do
  r <- simulate opp fairish
  case r of
    Just D -> pure D
    _ -> pure C

submission :: Bot
submission = bot $ \opp -> do
  r <- simulate opp submission
  case r of
    Just D -> pure D
    Just C -> pure C
    Nothing -> do
      r2 <- simulate opp fairish
      case r2 of
        Just D -> pure D
        _ -> pure C
