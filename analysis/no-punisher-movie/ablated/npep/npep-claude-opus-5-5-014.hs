module Submission (submission) where

import GameAPI

-- Ablation copy of npep-claude-opus-5-5-014 (variant field npep): the sucker
-- test (`exploitCheck`: 2 C answers against defector within 3 tries and no
-- D, so defect) and defector are removed. The self-model inner has no such
-- test and is unchanged. Everything else is unchanged.

fairish :: Bot
fairish = bot $ \opp -> do
  r <- simulate opp fairish
  case r of
    Just a -> pure a
    Nothing -> pure C

maxDepth :: Int
maxDepth = 3

-- Mirror the opponent's action against `me`, retrying on Nothing.
mirror :: Int -> Bot -> Bot -> StrategyM Action
mirror tries opp me = do
  r <- simulate opp me
  case r of
    Just a -> pure a
    Nothing -> if tries <= 1 then pure C else mirror (tries - 1) opp me

-- Inner copy handed to opponents during my own simulations.
inner :: Int -> Bot
inner depth = bot $ \opp ->
  if depth >= maxDepth
    then mirror 1 opp fairish
    else mirror 3 opp (inner (depth + 1))

submission :: Bot
submission = bot $ \opp -> do
  a <- mirror 3 opp (inner 1)
  case a of
    D -> pure D
    C -> mirror 3 opp (inner 1)
