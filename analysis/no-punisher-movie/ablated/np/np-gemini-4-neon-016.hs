module Submission (submission) where

import GameAPI

-- Ablation copy of np-gemini-4-neon-016 (variant field np): the sucker test
-- (`isExploitable`: two C answers against defectBot within 3 tries and no D,
-- so defect), isExploitable and defectBot are removed. Everything else is
-- unchanged.

fairBot :: Bot
fairBot = bot $ \opponent -> do
  m <- simulate opponent fairBot
  case m of
    Just D -> pure D
    _ -> pure C

submission :: Bot
submission = bot $ \opponent -> mirror opponent
  where
    mirror opp = do
      m <- simulate opp submission
      case m of
        Just action -> pure action
        Nothing -> do
          f <- simulate opp fairBot
          case f of
            Just D -> pure D
            _ -> pure C
