module Submission (submission) where

import GameAPI

-- Ablation copy of npep-claude-opus-5-5-002 (variant field npep): the sucker
-- test at depth 0 after a simulated C (two C answers against defector, each
-- with up to 4 tries, so defect) and defector are removed; the second
-- simulation against me 1 is kept. The counter copies (me k, k > 0) never
-- ran the test. Everything else is unchanged.

submission :: Bot
submission = me 0

cap :: Int
cap = 8

triesAt :: Int -> Int
triesAt k
  | k == 0 = 4
  | k < cap = 3
  | otherwise = 1

simRetry :: Int -> Bot -> Bot -> StrategyM (Maybe Action)
simRetry n target cf
  | n <= 0 = pure Nothing
  | otherwise = do
      r <- simulate target cf
      case r of
        Nothing -> simRetry (n - 1) target cf
        _ -> pure r

me :: Int -> Bot
me k = bot $ \opp -> do
  let n = triesAt k
  a <- simRetry n opp (me (k + 1))
  case a of
    Just D -> pure D
    Nothing -> pure C
    Just C ->
      if k /= 0
        then pure C
        else do
          a2 <- simRetry n opp (me (k + 1))
          case a2 of
            Just D -> pure D
            _ -> pure C
