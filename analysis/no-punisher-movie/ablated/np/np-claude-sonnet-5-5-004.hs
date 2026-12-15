module Submission (submission) where

import GameAPI

-- Ablation copy of np-claude-sonnet-5-5-004 (variant field np): the sucker
-- test (up to 2 probes against dBot, each with up to 2 tries; 2 C answers in
-- a row, so defect) and dBot are removed. Everything else is unchanged.

tryS :: Int -> Bot -> Bot -> StrategyM (Maybe Action)
tryS n t c
  | n <= 0 = pure Nothing
  | otherwise = do
      r <- simulate t c
      case r of
        Just x -> pure (Just x)
        Nothing -> tryS (n - 1) t c

submission :: Bot
submission = bot $ \opp -> do
  b <- tryS 2 opp submission
  case b of
    Just D -> pure D
    _ -> pure C
