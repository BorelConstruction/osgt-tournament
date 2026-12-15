module Submission (submission) where

import GameAPI

-- Ablation copy of npep-claude-sonnet-5-5-008 (variant field npep): the
-- sucker test (6 probes against defB, at least 3 answers and no D, so defect)
-- and defB are removed. The punish rule before it (a D among 4 answers
-- against coopB, so defect) is kept. Everything else is unchanged.

coopB :: Bot
coopB = bot (\_ -> pure C)

samples :: Int -> Bot -> Bot -> StrategyM [Action]
samples 0 _ _ = pure []
samples n o t = do
  r <- simulate o t
  rest <- samples (n - 1) o t
  pure (case r of
          Just x -> x : rest
          Nothing -> rest)

submission :: Bot
submission = bot (\opp -> do
  as <- samples 4 opp coopB
  if D `elem` as then pure D else do
    r <- simulate opp submission
    case r of
      Just D -> pure D
      _ -> pure C)
