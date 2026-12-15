module Submission (submission) where

import GameAPI

-- Ablation copy of npep-claude-sonnet-5-5-006 (variant field npep): the
-- sucker test (4 probes against defectB, no D and at least 2 C, so defect),
-- samples and defectB are removed. Everything else is unchanged.

retry :: Int -> Bot -> Bot -> StrategyM (Maybe Action)
retry n t c = do
  r <- simulate t c
  case r of
    Nothing | n > 1 -> retry (n - 1) t c
    _ -> pure r

submission :: Bot
submission = bot $ \opp -> do
  s <- retry 2 opp submission
  case s of
    Nothing -> pure C
    Just a -> pure a
