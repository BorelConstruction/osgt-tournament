module Submission (submission) where

import GameAPI

-- Ablation copy of np-claude-sonnet-5-5-010 (variant field np): the sucker
-- test (`exploitable`: up to 3 probes against defBot, each with up to 4 tries;
-- 3 C answers in a row, so defect), exploitable and defBot are removed.
-- Everything else is unchanged.

-- retry a simulation up to n times while it returns Nothing
sim :: Int -> Bot -> Bot -> StrategyM (Maybe Action)
sim n t c = do
  r <- simulate t c
  case r of
    Nothing | n > 1 -> sim (n - 1) t c
    _ -> pure r

submission :: Bot
submission = bot $ \opp -> do
  s <- sim 4 opp submission
  case s of
    Nothing -> pure C
    Just a -> pure a
