module Submission (submission) where

import GameAPI

-- Ablation copy of npep-claude-opus-5-5-009 (variant field npep): the sucker
-- test (up to 2 answers against defectBot within 5 tries, at least one and
-- all C, so defect) and defectBot are removed. The self-model inner has no
-- such test and is unchanged. Everything else is unchanged.

depthCap :: Int
depthCap = 30

-- Fair-like self used inside recursive simulations. Retries on Nothing,
-- and stops simulating (cooperates) beyond a depth cap to bound cost.
inner :: Int -> Bot
inner k = bot $ \opp ->
  if k >= depthCap
    then pure C
    else do
      r <- firstJust opp (inner (k + 1)) 5
      case r of
        Just D -> pure D
        _ -> pure C

firstJust :: Bot -> Bot -> Int -> StrategyM (Maybe Action)
firstJust opp cf tries
  | tries <= 0 = pure Nothing
  | otherwise = do
      r <- simulate opp cf
      case r of
        Just a -> pure (Just a)
        Nothing -> firstJust opp cf (tries - 1)

-- Collect up to `want` non-Nothing results using at most `tries` attempts.
samples :: Bot -> Bot -> Int -> Int -> StrategyM [Action]
samples opp cf want tries
  | want <= 0 || tries <= 0 = pure []
  | otherwise = do
      r <- simulate opp cf
      case r of
        Just a -> do
          rest <- samples opp cf (want - 1) (tries - 1)
          pure (a : rest)
        Nothing -> samples opp cf want (tries - 1)

submission :: Bot
submission = bot $ \opp -> do
  vsMe <- samples opp (inner 0) 2 5
  if all (== C) vsMe then pure C else pure D
