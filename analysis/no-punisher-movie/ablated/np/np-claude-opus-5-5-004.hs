module Submission (submission) where

import GameAPI

-- Ablation copy of np-claude-opus-5-5-004 (variant field np): the sucker test
-- (one C answer against defector, so defect) and defector are removed.
-- Everything else is unchanged.

-- Used inside our own simulations: plain mirror, Nothing -> C.
inner :: Bot
inner = bot $ \opp -> do
  r <- simulate opp inner
  case r of
    Just D -> pure D
    _ -> pure C

submission :: Bot
submission = bot $ \opp -> do
  r <- simulate opp inner
  case r of
    Just D -> pure D
    Just C -> pure C
    Nothing -> do
      r2 <- simulate opp inner
      case r2 of
        Just D -> pure D
        _ -> pure C
