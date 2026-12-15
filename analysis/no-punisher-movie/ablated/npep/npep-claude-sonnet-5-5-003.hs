module Submission (submission) where

import GameAPI

-- Ablation copy of npep-claude-sonnet-5-5-003 (variant field npep): the
-- sucker test (2 C answers in a row against defBot, so defect) and defBot are
-- removed. Everything else is unchanged.

mirror :: Bot -> Int -> StrategyM Action
mirror opp n = do
  r <- simulate opp submission
  case r of
    Just a -> pure a
    Nothing -> if n <= 0 then pure C else mirror opp (n - 1)

submission :: Bot
submission = bot $ \opp -> mirror opp 2
