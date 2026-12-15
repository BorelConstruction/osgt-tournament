module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gemini-4-neon-023 (variant field npep): the sucker
-- test run after a simulated C (C against defectBot, retried once after a
-- cut-off, then C or a cut-off on a second probe, so defect) and defectBot
-- are removed. Everything else is unchanged.

simulateRetry :: Bot -> Bot -> StrategyM (Maybe Action)
simulateRetry target cf = do
  r1 <- simulate target cf
  case r1 of
    Just a -> pure (Just a)
    Nothing -> simulate target cf

submission :: Bot
submission = bot $ \opponent -> do
  myMatch <- simulateRetry opponent submission
  case myMatch of
    Just D -> pure D
    Nothing -> pure C
    Just C -> pure C
