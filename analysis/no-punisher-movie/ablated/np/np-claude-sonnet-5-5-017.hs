module Submission (submission) where

import GameAPI

-- Ablation copy of np-claude-sonnet-5-5-017 (variant field np): the sucker
-- test (up to 4 probes against dB, each with up to 3 tries; 4 C answers in a
-- row, so defect) and dB are removed. Everything else is unchanged.

retry :: Int -> Bot -> Bot -> StrategyM (Maybe Action)
retry n t c
  | n <= 0 = pure Nothing
  | otherwise = do
      r <- simulate t c
      case r of
        Nothing -> retry (n - 1) t c
        j -> pure j

submission :: Bot
submission = bot $ \opp -> do
  s <- retry 3 opp submission
  case s of
    Just D -> pure D
    _ -> pure C
