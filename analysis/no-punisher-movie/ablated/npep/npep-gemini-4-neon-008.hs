module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gemini-4-neon-008 (variant field npep): the sucker
-- test (`checkExploitable`: C against defectBot, then C or a cut-off on a
-- second probe, so defect), checkExploitable and defectBot are removed.
-- Everything else is unchanged.

submission :: Bot
submission = bot $ \opponent -> do
  vsSelf <- simulate opponent submission
  case vsSelf of
    Just D -> pure D
    _ -> pure C
