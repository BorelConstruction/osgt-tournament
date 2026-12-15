module Submission (submission) where

import GameAPI

-- Ablation copy of np-claude-sonnet-5-5-014 (variant field np): the sucker
-- test (2 probes against dBot, each with up to 3 tries; at least one C and no
-- D, so defect) and dBot are removed. Everything else is unchanged.

-- try a simulation up to n times until it yields a result
try :: Int -> Bot -> Bot -> StrategyM (Maybe Action)
try n t c
  | n <= 0 = pure Nothing
  | otherwise = do
      r <- simulate t c
      case r of
        Nothing -> try (n - 1) t c
        _ -> pure r

submission :: Bot
submission = bot $ \opp -> do
  s <- try 3 opp submission
  case s of
    Just D -> pure D
    _ -> pure C
