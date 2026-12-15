module Submission (submission) where

import GameAPI

-- Ablation copy of npep-claude-sonnet-5-5-017 (variant field npep): the
-- sucker test (`probe`: no D and at least 2 C in 5 probes against defBot, so
-- defect), probe and defBot are removed from play. play also defines the
-- self-model selfAt (d + 1), so the self-model loses the test too.
-- Everything else is unchanged.

selfAt :: Int -> Bot
selfAt d = bot (play d)

sim3 :: Int -> Bot -> Bot -> StrategyM (Maybe Action)
sim3 n t c = do
  r <- simulate t c
  case r of
    Nothing | n > 1 -> sim3 (n - 1) t c
    _ -> pure r

play :: Int -> Bot -> StrategyM Action
play d opp
  | d >= 3 = pure C
  | otherwise = do
      r2 <- sim3 3 opp (selfAt (d + 1))
      case r2 of
        Just D -> pure D
        _ -> pure C

submission :: Bot
submission = selfAt 0
