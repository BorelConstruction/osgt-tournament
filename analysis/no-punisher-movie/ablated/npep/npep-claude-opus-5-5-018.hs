module Submission (submission) where

import GameAPI

-- Ablation copy of npep-claude-opus-5-5-018 (variant field npep): the sucker
-- test at depth 0 (`probe`: 4 C answers against defectBot within 6 tries and
-- no D, so defect) and defectBot are removed. The counter copies (mk k,
-- k > 0) never ran the test. Everything else is unchanged.

-- Below this depth, retry simulations that return Nothing.
retryDepth :: Int
retryDepth = 20

submission :: Bot
submission = mk 0

mirror :: Bot -> Bot -> Int -> StrategyM Action
mirror _ _ 0 = pure C
mirror opp me n = do
  r <- simulate opp me
  case r of
    Just a -> pure a
    Nothing -> mirror opp me (n - 1)

mk :: Int -> Bot
mk k = bot $ \opp -> do
  let me = mk (k + 1)
      tries = if k < retryDepth then 3 else 1
  a1 <- mirror opp me tries
  if a1 == D
    then pure D
    else if k == 0
      then mirror opp me tries
      else pure C
