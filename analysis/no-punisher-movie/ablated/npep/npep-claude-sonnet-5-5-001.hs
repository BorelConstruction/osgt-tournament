module Submission (submission) where

import GameAPI

-- Ablation copy of npep-claude-sonnet-5-5-001 (variant field npep): the
-- sucker test (`probe`: up to 4 probes against defBot, some C and no D, so
-- defect), probe and defBot are removed. Everything else is unchanged.

submission :: Bot
submission = bot $ \opp -> mirror opp

mirror :: Bot -> StrategyM Action
mirror opp = do
  r2 <- simulate opp submission
  case r2 of
    Just D -> pure D
    Just C -> pure C
    Nothing -> do
      r3 <- simulate opp submission
      case r3 of
        Just D -> pure D
        _ -> pure C
