module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gpt-6.1-sol-005 (variant field npep): the sucker
-- test (a C answer against defector, retried once after a cut-off, so
-- defect) and defector are removed. Everything else is unchanged.

reference :: Bot
reference = bot $ \opponent -> do
  response <- simulate opponent reference
  pure $ case response of
    Just D -> D
    _ -> C

probe :: Bot -> Bot -> StrategyM (Maybe Action)
probe opponent counterfactual = do
  result <- simulate opponent counterfactual
  case result of
    Nothing -> simulate opponent counterfactual
    _ -> pure result

submission :: Bot
submission = bot $ \opponent -> do
  firstFair <- probe opponent reference
  case firstFair of
    Just D -> pure D
    _ -> do
      secondFair <- probe opponent reference
      pure $ case secondFair of
        Just D -> D
        _ -> C
