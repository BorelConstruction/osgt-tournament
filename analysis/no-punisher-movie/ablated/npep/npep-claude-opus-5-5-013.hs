module Submission (submission) where

import GameAPI

-- Ablation copy of npep-claude-opus-5-5-013 (variant field npep): the sucker
-- test (`cooperatesWithDefector`: 3 C answers in a row against defectBot,
-- each with up to 3 tries, so defect), its retry helper tryN and defectBot
-- are removed. The fallback against fairProbe after a cut-off is kept.
-- Everything else is unchanged.

fairProbe :: Bot
fairProbe = bot $ \o -> do
  r <- simulate o fairProbe
  pure (case r of
          Just D -> D
          _ -> C)

submission :: Bot
submission = bot $ \opp -> do
  r <- simulate opp submission
  case r of
    Just a -> pure a
    Nothing -> do
      f <- simulate opp fairProbe
      pure (if f == Just D then D else C)
