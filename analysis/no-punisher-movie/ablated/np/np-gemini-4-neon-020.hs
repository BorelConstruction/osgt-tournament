module Submission (submission) where

import GameAPI

-- Ablation copy of np-gemini-4-neon-020 (variant field np): the sucker test
-- (two C answers against defectBot, so defect) and defectBot are removed.
-- Everything else is unchanged.

submission :: Bot
submission = bot $ \opponent -> mirror opponent
  where
    mirror opponent = do
      reply <- simulate opponent submission
      case reply of
        Just D -> pure D
        _ -> pure C
