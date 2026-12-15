module Submission (submission) where

import GameAPI

-- Ablation copy of np-claude-opus-5-5-010 (variant field np): the sucker test
-- (run when the mirror did not answer D: two C answers against defector, each
-- with up to 3 tries, so defect) and defector are removed. Everything else is
-- unchanged.

-- retry a simulation up to n times while it returns Nothing
simRetry :: Int -> Bot -> Bot -> StrategyM (Maybe Action)
simRetry n a b = do
  r <- simulate a b
  case r of
    Nothing | n > 1 -> simRetry (n - 1) a b
    _ -> pure r

submission :: Bot
submission = bot $ \opp -> do
  r <- simRetry 3 opp submission
  case r of
    Just D -> pure D
    _ -> pure C
