module Submission (submission) where

import GameAPI

-- Ablation copy of npep-claude-opus-5-5-004 (variant field npep): the sucker
-- test (`exploitable`: 3 C answers against defector within 6 tries and no D,
-- so defect) and defector are removed. The fallback against fair after a
-- cut-off is kept. Everything else is unchanged.

fair :: Bot
fair = bot $ \opp -> do
  r <- simulate opp fair
  pure (maybe C id r)

submission :: Bot
submission = bot $ \opp -> do
  r <- simulate opp submission
  case r of
    Just a -> pure a
    Nothing -> do
      f <- simulate opp fair
      pure (maybe C id f)
