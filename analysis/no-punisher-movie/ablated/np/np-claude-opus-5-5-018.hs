module Submission (submission) where

import GameAPI

-- Ablation copy of np-claude-opus-5-5-018 (variant field np): the sucker test
-- at depth 0 (`exploitable`: 3 C answers against defector within 8 tries and
-- no D, so defect) and defector are removed. Everything else is unchanged.

depthCap :: Int
depthCap = 15

-- Simulate opponent vs us, retrying on Nothing; default C.
mirror :: Bot -> Bot -> Int -> StrategyM Action
mirror _ _ 0 = pure C
mirror opp me n = do
  r <- simulate opp me
  case r of
    Just a -> pure a
    Nothing -> mirror opp me (n - 1)

mkBot :: Int -> Bot
mkBot d = bot $ \opp ->
  if d >= depthCap
    then pure C
    else mirror opp (mkBot (d + 1)) (if d < 2 then 4 else 1)

submission :: Bot
submission = mkBot 0
