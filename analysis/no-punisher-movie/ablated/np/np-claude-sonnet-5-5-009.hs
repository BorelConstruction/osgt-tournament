module Submission (submission) where

import GameAPI

-- Ablation copy of np-claude-sonnet-5-5-009 (variant field np): the sucker
-- test (`naive`: at least 3 answers in 5 probes against dBot, all C, so
-- defect) and dBot are removed, so submission goes straight to mirror.
-- Everything else is unchanged.

mirror :: Int -> Bot -> StrategyM Action
mirror n opp = do
  r <- simulate opp submission
  case r of
    Just x -> pure x
    Nothing -> if n <= 0 then pure C else mirror (n - 1) opp

submission :: Bot
submission = bot (\opp -> mirror 3 opp)
