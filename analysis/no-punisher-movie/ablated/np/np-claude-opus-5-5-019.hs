module Submission (submission) where

import GameAPI

-- Ablation copy of np-claude-opus-5-5-019 (variant field np): the sucker test
-- (`probe`: up to 3 answers against defector within 5 tries, stopping at the
-- first D; at least 2 answers, all C, so defect) and defector are removed.
-- player also defines the counter copy (player (d + 1)), so the copy loses
-- the test too. Everything else is unchanged.

maxDepth :: Int
maxDepth = 12

submission :: Bot
submission = player 0

player :: Int -> Bot
player d = bot $ \opp -> do
  if d >= maxDepth
    then pure C
    else do
      let me = player (d + 1)
      r <- simulate opp me
      r' <- case r of
        Nothing -> simulate opp me
        _ -> pure r
      case r' of
        Just D -> pure D
        _ -> pure C
