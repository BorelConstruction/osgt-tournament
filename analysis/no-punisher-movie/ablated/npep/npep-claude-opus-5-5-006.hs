module Submission (submission) where

import GameAPI

-- Ablation copy of npep-claude-opus-5-5-006 (variant field npep): the sucker
-- test (two C answers against defector, each with up to 3 tries, so defect)
-- and defector are removed. fairProxy, the bot the opponent is simulated
-- against, has no such test and is unchanged. Everything else is unchanged.

fairProxy :: Bot
fairProxy = bot $ \opp -> do
  r <- simulate opp fairProxy
  pure (case r of
          Just D -> D
          _ -> C)

simRetry :: Int -> Bot -> Bot -> StrategyM (Maybe Action)
simRetry n opp b = do
  r <- simulate opp b
  case r of
    Nothing | n > 1 -> simRetry (n - 1) opp b
    _ -> pure r

submission :: Bot
submission = bot $ \opp -> do
  r <- simRetry 4 opp fairProxy
  pure (case r of
          Just D -> D
          _ -> C)
