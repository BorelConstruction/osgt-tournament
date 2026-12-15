module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gpt-6-astra-011 (variant field npep): the sucker test
-- (a C answer against defector, retried once after a cut-off, so defect) and
-- defector are removed, so submission starts with the probe against
-- reciprocator. Everything else is unchanged.

reciprocator :: Bot
reciprocator = bot $ \opponent -> do
  result <- simulate opponent reciprocator
  pure $ case result of
    Just action -> action
    Nothing -> C

probe :: Bot -> Bot -> StrategyM (Maybe Action)
probe opponent alternative = do
  result <- simulate opponent alternative
  case result of
    Nothing -> simulate opponent alternative
    _ -> pure result

submission :: Bot
submission = bot $ \opponent -> do
  reciprocal <- probe opponent reciprocator
  pure $ case reciprocal of
    Just C -> C
    _ -> D
