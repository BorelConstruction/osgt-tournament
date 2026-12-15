module Submission (submission) where

import GameAPI

-- Ablation copy of np-claude-sonnet-5-5-012 (variant field np): the sucker
-- test (`probe`: at least one C and no D in 4 probes against dBot, so
-- defect), probe and dBot are removed, so submission goes straight to retry.
-- Everything else is unchanged.

retry :: Bot -> Int -> StrategyM Action
retry _ 0 = pure C
retry opp n = do
  s <- simulate opp submission
  case s of
    Nothing -> retry opp (n - 1)
    Just a -> pure a

submission :: Bot
submission = bot $ \opp -> retry opp 2
