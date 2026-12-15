module Submission (submission) where

import GameAPI

-- Ablation copy of np-claude-opus-5-5-002 (variant field np): the sucker test
-- (two C answers against defector, so defect) and defector are removed.
-- Everything else is unchanged.

cooperator :: Bot
cooperator = bot (\_ -> pure C)

submission :: Bot
submission = bot $ \opponent -> do
  reply <- simulate opponent submission
  case reply of
    Just D -> pure D
    Just C -> pure C
    Nothing -> do
      vc <- simulate opponent cooperator
      pure (if vc == Just D then D else C)
