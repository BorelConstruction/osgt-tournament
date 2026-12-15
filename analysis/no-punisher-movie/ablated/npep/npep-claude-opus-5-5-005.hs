module Submission (submission) where

import GameAPI

-- Ablation copy of npep-claude-opus-5-5-005 (variant field npep): the sucker
-- test run after a mirror answer that is not D (`exploitable`: 4 C answers
-- against defector within 6 tries before a second D, so defect) and defector
-- are removed. mk also defines the counter copy (mk (depth + 1)), so the
-- copy loses the test too. Everything else is unchanged.

submission :: Bot
submission = mk 0

mk :: Int -> Bot
mk depth = bot $ \opponent -> do
  let attempts = if depth < 3 then 3 else 1 :: Int
      me = mk (depth + 1)
      tryMain n
        | n <= 0 = pure Nothing
        | otherwise = do
            r <- simulate opponent me
            case r of
              Nothing -> tryMain (n - 1)
              _ -> pure r
  r <- tryMain attempts
  case r of
    Just D -> pure D
    _ -> pure C
