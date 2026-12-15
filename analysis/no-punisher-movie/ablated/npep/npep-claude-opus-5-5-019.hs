module Submission (submission) where

import GameAPI

-- Ablation copy of npep-claude-opus-5-5-019 (variant field npep): the sucker
-- test at depth 0 (`allCoop`: 3 C answers against dBot within 5 tries and no
-- D, so defect), allCoop and dBot are removed. The counter copies (mk n,
-- n > 0) and fairT never ran the test. Everything else is unchanged.

submission :: Bot
submission = mk 0

maxDepth :: Int
maxDepth = 5

-- FairBot-style tail: mirror, Nothing -> C, hard stop after k levels
fairT :: Int -> Bot
fairT k = bot $ \opp ->
  if k <= 0
    then pure C
    else do
      r <- simulate opp (fairT (k - 1))
      pure (maybe C id r)

-- first real result within k attempts
simRetry :: Bot -> Bot -> Int -> StrategyM (Maybe Action)
simRetry _ _ 0 = pure Nothing
simRetry opp b k = do
  r <- simulate opp b
  case r of
    Nothing -> simRetry opp b (k - 1)
    _ -> pure r

mk :: Int -> Bot
mk n = bot $ \opp ->
  if n >= maxDepth
    then do
      r <- simulate opp (fairT 30)
      pure (maybe C id r)
    else if n > 0
      then do
        r <- simRetry opp (mk (n + 1)) 2
        pure (maybe C id r)
      else do
        r1 <- simRetry opp (mk (n + 1)) 3
        if r1 == Just D
          then pure D
          else do
            r2 <- simRetry opp (mk (n + 1)) 2
            pure (if r2 == Just D then D else C)
