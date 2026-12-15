module Submission (submission) where

import GameAPI

-- Ablation copy of np-claude-opus-5-5-009 (variant field np): the sucker test
-- at depth 0 (`coopsWithDefector`: 3 C answers in a row against defector,
-- each with up to 2 tries, so defect) and defector are removed. Everything
-- else is unchanged.

submission :: Bot
submission = me 0

-- absolute safety cap
hardCap :: Int
hardCap = 30

-- simulate, retrying up to k times when the call returns Nothing
simR :: Int -> Bot -> Bot -> StrategyM (Maybe Action)
simR k opp b = do
  r <- simulate opp b
  case r of
    Nothing | k > 1 -> simR (k - 1) opp b
    _ -> pure r

retries :: Int -> Int
retries depth
  | depth < 4 = 3
  | depth < 12 = 2
  | otherwise = 1

mirrorOnce :: Int -> Bot -> StrategyM Action
mirrorOnce depth opp = do
  r <- simR (retries depth) opp (me (depth + 1))
  case r of
    Just D -> pure D
    _ -> pure C

me :: Int -> Bot
me depth = bot $ \opp ->
  if depth >= hardCap
    then pure C
    else if depth == 0
      then do
        a <- mirrorOnce depth opp
        if a == D
          then pure D
          else mirrorOnce depth opp
      else mirrorOnce depth opp
