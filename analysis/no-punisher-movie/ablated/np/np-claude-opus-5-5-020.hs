module Submission (submission) where

import GameAPI

-- Ablation copy of np-claude-opus-5-5-020 (variant field np): the sucker test
-- (run when the mirror did not answer D: two C answers against defector, each
-- with up to 3 tries, so defect) and defector are removed. Everything else is
-- unchanged.

simRetry :: Int -> Bot -> Bot -> StrategyM (Maybe Action)
simRetry n opp b = do
  r <- simulate opp b
  case r of
    Nothing | n > 1 -> simRetry (n - 1) opp b
    _ -> pure r

submission :: Bot
submission = bot $ \opp -> do
  m <- simRetry 3 opp submission
  case m of
    Just D -> pure D
    _ -> pure C
