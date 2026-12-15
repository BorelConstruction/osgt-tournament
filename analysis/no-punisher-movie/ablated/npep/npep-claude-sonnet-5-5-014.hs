module Submission (submission) where

import GameAPI

-- Ablation copy of npep-claude-sonnet-5-5-014 (variant field npep): the
-- sucker test (`confirmC`: 3 C answers and no D within 8 tries against
-- defBot, so defect), confirmC and defBot are removed. Everything else is
-- unchanged.

tryS :: Int -> Bot -> Bot -> StrategyM (Maybe Action)
tryS n t c
  | n <= 0 = pure Nothing
  | otherwise = do
      r <- simulate t c
      case r of
        Nothing -> tryS (n - 1) t c
        _ -> pure r

submission :: Bot
submission = bot $ \opp -> do
  r <- tryS 3 opp submission
  case r of
    Just D -> pure D
    _ -> pure C
