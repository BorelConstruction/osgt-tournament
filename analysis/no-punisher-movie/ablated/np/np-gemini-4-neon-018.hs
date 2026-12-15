module Submission (submission) where

import GameAPI

-- Ablation copy of np-gemini-4-neon-018 (variant field np): the sucker test
-- (two C answers against defectBot, each probe retried once after a cut-off,
-- so defect), probeDefect and defectBot are removed. Everything else is
-- unchanged.

fairBot :: Bot
fairBot = bot (\opponent -> do
  m <- simulate opponent fairBot
  case m of
    Nothing -> pure C
    Just a  -> pure a)

submission :: Bot
submission = bot $ \opponent -> mirror opponent

mirror :: Bot -> StrategyM Action
mirror opponent = do
  m <- simulate opponent submission
  case m of
    Just a  -> pure a
    Nothing -> do
      f <- simulate opponent fairBot
      case f of
        Just D -> pure D
        _      -> pure C
