module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gemini-4-neon-007 (variant field npep): the sucker
-- test (a C answer against defectBot within 2 tries, so defect) and defectBot
-- are removed. Everything else is unchanged.

mirrorBot :: Bot
mirrorBot = bot $ \opponent -> do
  reply <- simulate opponent mirrorBot
  case reply of
    Nothing -> pure C
    Just action -> pure action

simulateWithRetries :: Int -> Bot -> Bot -> StrategyM (Maybe Action)
simulateWithRetries 0 _ _ = pure Nothing
simulateWithRetries n target counterfactual = do
  res <- simulate target counterfactual
  case res of
    Just action -> pure (Just action)
    Nothing -> simulateWithRetries (n - 1) target counterfactual

submission :: Bot
submission = bot $ \opponent -> do
  reply <- simulateWithRetries 3 opponent mirrorBot
  case reply of
    Just action -> pure action
    Nothing -> pure C
