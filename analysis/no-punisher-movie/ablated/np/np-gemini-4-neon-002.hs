module Submission (submission) where

import GameAPI

-- Ablation copy of np-gemini-4-neon-002 (variant field np): the sucker test
-- (`exploitable`: C against defectBot, then C or a cut-off on a second probe,
-- so defect) and defectBot are removed. Everything else is unchanged.

submission :: Bot
submission = bot $ \opponent -> do
  r2 <- simulate opponent submission
  case r2 of
    Just action -> pure action
    Nothing -> pure C
