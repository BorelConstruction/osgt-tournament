module Submission (submission) where

import GameAPI

-- Ablation copy of npep-claude-opus-5-5-012 (variant field npep): the sucker
-- test (`exploitable`: two probes against defector, no D and at least one C,
-- so defect) and defector are removed. The 1-in-100 roll to cooperate is
-- kept. Everything else is unchanged.

submission :: Bot
submission = bot $ \opponent -> do
  roll <- uniform 100
  if roll == 0
    then pure C
    else do
      vsMe <- simulate opponent submission
      case vsMe of
        Just D -> pure D
        _ -> pure C
