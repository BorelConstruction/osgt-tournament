module Submission (submission) where

import GameAPI

-- Ablation copy of npep-claude-sonnet-5-5-004 (variant field npep): the
-- sucker test (exploitable: 2 C answers in a row against defBot, each with up
-- to 2 tries, so defect) and defBot are removed. Everything else is
-- unchanged.

sim :: Int -> Bot -> Bot -> StrategyM (Maybe Action)
sim 0 _ _ = pure Nothing
sim n t c = do
  r <- simulate t c
  case r of
    Nothing -> sim (n - 1) t c
    _ -> pure r

submission :: Bot
submission = bot $ \opp -> do
  k <- uniform 5
  if k == 0
    then pure C
    else do
      r <- sim 2 opp submission
      case r of
        Just D -> pure D
        _ -> pure C
