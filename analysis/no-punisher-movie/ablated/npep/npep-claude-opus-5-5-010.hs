module Submission (submission) where

import GameAPI

-- Ablation copy of npep-claude-opus-5-5-010 (variant field npep): the sucker
-- test (two C answers against defectBot, each with up to k tries, so defect)
-- and defectBot are removed. mk also defines the self-model inner (mk 1), so
-- inner loses the test too. Everything else is unchanged.

-- retry a simulation up to k times while it returns Nothing
simRetry :: Int -> Bot -> Bot -> StrategyM (Maybe Action)
simRetry k opp b = do
  r <- simulate opp b
  case r of
    Nothing | k > 1 -> simRetry (k - 1) opp b
    _ -> pure r

mk :: Int -> Bot
mk k = bot $ \opponent -> do
  m <- simRetry k opponent inner
  case m of
    Just D -> pure D
    _ -> pure C

inner :: Bot
inner = mk 1

submission :: Bot
submission = mk 3
