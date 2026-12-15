module Submission (submission) where

import GameAPI

-- Ablation copy of npep-claude-sonnet-5-5-015 (variant field npep): the
-- sucker test (`allCoop`: 4 C answers in a row against defectB, each with up
-- to 3 tries, so defect), allCoop and defectB are removed. Everything else is
-- unchanged.

retry :: Int -> StrategyM (Maybe Action) -> StrategyM (Maybe Action)
retry n act = do
  r <- act
  case r of
    Nothing | n > 1 -> retry (n - 1) act
    _ -> pure r

submission :: Bot
submission = bot $ \opp -> do
  s <- retry 2 (simulate opp submission)
  case s of
    Just D -> pure D
    _ -> pure C
