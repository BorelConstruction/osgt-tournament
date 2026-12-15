module Submission (submission) where

import GameAPI

-- Ablation copy of npep-claude-sonnet-5-5-012 (variant field npep): the
-- sucker test (3 probes against dBot, no D and at least 2 C, so defect) and
-- dBot are removed. Everything else is unchanged.

try :: Int -> Bot -> Bot -> StrategyM (Maybe Action)
try n t c
  | n <= 0 = pure Nothing
  | otherwise = do
      r <- simulate t c
      case r of
        Nothing -> try (n - 1) t c
        _ -> pure r

submission :: Bot
submission = bot $ \opp -> do
  s <- try 3 opp submission
  case s of
    Nothing -> pure C
    Just a -> pure a
