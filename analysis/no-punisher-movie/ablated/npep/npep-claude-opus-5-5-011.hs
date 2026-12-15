module Submission (submission) where

import GameAPI

-- Ablation copy of npep-claude-opus-5-5-011 (variant field npep): the sucker
-- test (`exploitable`: a C answer against defectBot, with one retry, then a
-- second probe that is not D, so defect) and defectBot are removed.
-- Everything else is unchanged.

simRetry :: Bot -> Bot -> StrategyM (Maybe Action)
simRetry a b = do
  r <- simulate a b
  case r of
    Nothing -> simulate a b
    _ -> pure r

submission :: Bot
submission = bot $ \opp -> do
  r <- simRetry opp submission
  case r of
    Just D -> pure D
    _ -> pure C
