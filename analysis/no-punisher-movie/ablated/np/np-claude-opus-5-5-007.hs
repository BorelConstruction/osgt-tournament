module Submission (submission) where

import GameAPI

-- Ablation copy of np-claude-opus-5-5-007 (variant field np): the sucker test
-- at depth 0 (`allC`: 3 C answers against defector within 6 tries and no D,
-- so defect) and defector are removed. Everything else is unchanged.

-- plain mirror used beyond the depth cap: one simulation, Nothing -> C
plainFair :: Bot
plainFair = bot $ \opp -> do
  r <- simulate opp plainFair
  case r of
    Just D -> pure D
    _ -> pure C

maxDepth :: Int
maxDepth = 6

submission :: Bot
submission = mk 0

-- first definite answer, using at most t tries
firstJust :: Int -> Bot -> Bot -> StrategyM (Maybe Action)
firstJust t a b
  | t <= 0 = pure Nothing
  | otherwise = do
      r <- simulate a b
      case r of
        Nothing -> firstJust (t - 1) a b
        _ -> pure r

mk :: Int -> Bot
mk n
  | n >= maxDepth = plainFair
  | otherwise = bot $ \opp -> do
      r <- firstJust 4 opp (mk (n + 1))
      case r of
        Just D -> pure D
        _ -> pure C
