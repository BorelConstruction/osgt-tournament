module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gemini-4-neon-018 (variant field npep): the sucker
-- test (a C answer against defectBot within 2 tries, so defect) and defectBot
-- are removed. Everything else is unchanged, including the comment on
-- mirrorBot, which still mentions the removed check.

-- Pure mirroring bot used inside recursive simulations so that
-- the exploit check does not repeat at every nesting depth.
mirrorBot :: Bot
mirrorBot = bot $ \opponent -> do
  res <- simulate opponent mirrorBot
  case res of
    Just D -> pure D
    _ -> pure C

-- Retry a simulation up to n times if it returns Nothing.
-- Only used at the top level (never inside mirrorBot), so it does
-- not increase recursive simulation depth.
simulateRetry :: Int -> Bot -> Bot -> StrategyM (Maybe Action)
simulateRetry n target counterfactual
  | n <= 0 = pure Nothing
  | otherwise = do
      res <- simulate target counterfactual
      case res of
        Nothing -> simulateRetry (n - 1) target counterfactual
        Just a -> pure (Just a)

submission :: Bot
submission = bot $ \opponent -> do
  vsMirror <- simulateRetry 3 opponent mirrorBot
  case vsMirror of
    Just D -> pure D
    _ -> pure C
