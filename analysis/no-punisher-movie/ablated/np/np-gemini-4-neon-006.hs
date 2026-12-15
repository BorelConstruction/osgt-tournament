module Submission (submission) where

import GameAPI

-- Ablation copy of np-gemini-4-neon-006 (variant field np): the sucker test
-- (two C answers against defectBot, each probe retried once after a cut-off,
-- so defect), simOnceRetry and defectBot are removed. Everything else is
-- unchanged.

fairBot :: Bot
fairBot = bot $ \opponent -> do
  res <- simulate opponent fairBot
  case res of
    Just D -> pure D
    _ -> pure C

submission :: Bot
submission = bot $ \opponent -> mirror opponent
  where
    mirror opponent = do
      res <- simulate opponent submission
      case res of
        Just D -> pure D
        Just C -> pure C
        Nothing -> do
          fallback <- simulate opponent fairBot
          case fallback of
            Just D -> pure D
            _ -> pure C
