module Submission (submission) where

import GameAPI

-- Ablation copy of np-claude-opus-5-5-014 (variant field np): the sucker tests
-- are removed from submission (`exploitable`: 3 C answers against defector
-- within 6 tries and no D, so defect) and from its self-model inner (the same
-- test within 5 tries, run when the mirror did not answer D), together with
-- defector. Everything else is unchanged.

-- Collect up to `want` real samples of the opponent vs `me`, in `tries` attempts.
samples :: Bot -> Bot -> Int -> Int -> StrategyM [Action]
samples opp me want tries
  | want <= 0 || tries <= 0 = pure []
  | otherwise = do
      r <- simulate opp me
      case r of
        Just a -> do
          rest <- samples opp me (want - 1) (tries - 1)
          pure (a : rest)
        Nothing -> samples opp me want (tries - 1)

-- Used inside simulations: single mirror attempt, Nothing grounds to C.
inner :: Bot
inner = bot $ \opp -> do
  r <- simulate opp inner
  case r of
    Just D -> pure D
    _ -> pure C

submission :: Bot
submission = bot $ \opp -> do
  xs <- samples opp inner 2 4
  if D `elem` xs
    then pure D
    else pure C
