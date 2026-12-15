module Submission (submission) where

import GameAPI

-- Ablation copy of np-claude-sonnet-5-5-015 (variant field np): the sucker
-- test (`confirm`: up to 3 probes against defectB, each with up to 4 tries; 3
-- C answers in a row, so defect), confirm and defectB are removed. Everything
-- else is unchanged.

retry :: Int -> StrategyM (Maybe Action) -> StrategyM (Maybe Action)
retry n act = do
  r <- act
  case r of
    Nothing -> if n > 1 then retry (n - 1) act else pure Nothing
    _ -> pure r

submission :: Bot
submission = bot $ \opp -> do
  s <- retry 4 (simulate opp submission)
  case s of
    Nothing -> pure C
    Just a -> pure a
