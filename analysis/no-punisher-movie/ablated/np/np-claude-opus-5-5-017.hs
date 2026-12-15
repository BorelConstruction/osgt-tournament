module Submission (submission) where

import GameAPI

-- Ablation copy of np-claude-opus-5-5-017 (variant field np): the sucker test
-- (`allC`: 3 C answers against defectB within 6 tries and no D, so defect)
-- and defectB are removed. play also defines the counter copy (mk (n + 1)),
-- so the copy loses the test too. Everything else is unchanged.

submission :: Bot
submission = mk 0

mk :: Int -> Bot
mk n = bot (play n)

-- simulate, retrying on Nothing up to k attempts
simR :: Int -> Bot -> Bot -> StrategyM (Maybe Action)
simR k a b = do
  r <- simulate a b
  case r of
    Nothing | k > 1 -> simR (k - 1) a b
    _ -> pure r

play :: Int -> Bot -> StrategyM Action
play n opp
  | n >= 30 = pure C
  | otherwise = do
      r <- simR 4 opp (mk (n + 1))
      pure (case r of
              Just D -> D
              _ -> C)
