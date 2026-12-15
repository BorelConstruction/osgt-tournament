module Submission (submission) where

import GameAPI

-- Ablation copy of np-claude-sonnet-5-5-011 (variant field np): the sucker
-- test (`confirm`: up to 4 probes against dBot, each with up to 5 tries; 4 C
-- answers in a row, so defect), confirm and dBot are removed. Everything else
-- is unchanged.

-- retry up to n times until a simulation actually runs
definite :: Int -> Bot -> Bot -> StrategyM (Maybe Action)
definite n target cf
  | n <= 0 = pure Nothing
  | otherwise = do
      r <- simulate target cf
      case r of
        Nothing -> definite (n - 1) target cf
        j -> pure j

submission :: Bot
submission = bot $ \opp -> do
  s <- definite 4 opp submission
  case s of
    Just D -> pure D
    _ -> pure C
