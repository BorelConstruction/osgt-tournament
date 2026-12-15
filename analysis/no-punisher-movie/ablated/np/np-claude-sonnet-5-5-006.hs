module Submission (submission) where

import GameAPI

-- Ablation copy of np-claude-sonnet-5-5-006 (variant field np): the sucker
-- test (3 probes against dBot, at least one C and no D, so defect) and dBot
-- are removed. Everything else is unchanged.

trySim :: Int -> Bot -> Bot -> StrategyM (Maybe Action)
trySim n t c
  | n <= 0 = pure Nothing
  | otherwise = do
      r <- simulate t c
      case r of
        Nothing -> trySim (n - 1) t c
        _ -> pure r

submission :: Bot
submission = bot $ \opp -> do
  s <- trySim 3 opp submission
  case s of
    Just a -> pure a
    Nothing -> pure C
