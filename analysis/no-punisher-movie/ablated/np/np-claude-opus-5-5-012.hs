module Submission (submission) where

import GameAPI

-- Ablation copy of np-claude-opus-5-5-012 (variant field np): the sucker test
-- (`suckerTest`: 3 C answers against defectBot within 6 tries and no D, so
-- defect) and defectBot are removed. Everything else is unchanged.

-- Simulate opponent against `me`, retrying on Nothing up to n tries.
mirror :: Bot -> Bot -> Int -> StrategyM Action
mirror opp me n
  | n <= 0 = pure C
  | otherwise = do
      r <- simulate opp me
      case r of
        Just a -> pure a
        Nothing -> mirror opp me (n - 1)

-- What opponents face inside our simulations: a grounded mirror bot.
inner :: Bot
inner = bot $ \opp -> mirror opp inner 1

submission :: Bot
submission = bot $ \opp -> mirror opp inner 4
