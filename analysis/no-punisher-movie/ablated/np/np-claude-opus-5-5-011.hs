module Submission (submission) where

import GameAPI

-- Ablation copy of np-claude-opus-5-5-011 (variant field np): the sucker test
-- (two C answers against defector, each with one retry after a cut-off, so
-- defect) and defector are removed. Everything else is unchanged.

-- simulate, retrying once if the call did not run
sim2 :: Bot -> Bot -> StrategyM (Maybe Action)
sim2 a b = do
  r <- simulate a b
  case r of
    Nothing -> simulate a b
    _ -> pure r

submission :: Bot
submission = bot $ \opp -> do
  r2 <- sim2 opp submission
  case r2 of
    Just D -> do
      r3 <- simulate opp submission
      pure (if r3 == Just C then C else D)
    _ -> pure C
