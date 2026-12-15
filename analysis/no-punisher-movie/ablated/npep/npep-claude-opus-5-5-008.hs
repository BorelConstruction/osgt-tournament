module Submission (submission) where

import GameAPI

-- Ablation copy of npep-claude-opus-5-5-008 (variant field npep): the sucker
-- test run after two mirror answers that are not D (`alwaysCoopVsD`: 5 C
-- answers in a row against defector, each with up to 3 tries, so defect) and
-- defector are removed. The self-model innerN has no such test and is
-- unchanged. Everything else is unchanged.

-- Stand-in for ourselves inside our own simulations: a mirror.
-- The first few levels retry when a simulation returns Nothing (so that
-- opponents testing us against DefectBot see a reliable D); deeper levels
-- are plain FairBot-style (Nothing counts as C) so chains end quickly.
innerN :: Int -> Bot
innerN n = bot $ \opp -> do
  r <- simRetry (if n > 0 then 3 else 1) opp (innerN (n - 1))
  pure (if r == Just D then D else C)

-- Retry a simulation a few times when it returns Nothing.
simRetry :: Int -> Bot -> Bot -> StrategyM (Maybe Action)
simRetry n opp x = do
  r <- simulate opp x
  case r of
    Nothing | n > 1 -> simRetry (n - 1) opp x
    _ -> pure r

submission :: Bot
submission = bot $ \opp -> do
  let me = innerN 3
  a1 <- simRetry 4 opp me
  if a1 == Just D
    then pure D
    else do
      a2 <- simRetry 4 opp me
      if a2 == Just D
        then pure D
        else pure C
