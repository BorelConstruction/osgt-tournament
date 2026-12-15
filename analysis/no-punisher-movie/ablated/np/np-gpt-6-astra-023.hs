module Submission (submission) where

import GameAPI

-- Ablation copy of np-gpt-6-astra-023 (variant field np): the sucker test
-- (`probe`: 3 C answers against defector within 5 tries, so defect) and
-- defector are removed, so submission goes straight to reciprocate.
-- Everything else is unchanged.

plainReference :: Bot
plainReference = bot $ \opponent -> do
  response <- simulate opponent plainReference
  pure $ case response of
    Just action -> action
    Nothing -> C

reference :: Int -> Bot
reference depth
  | depth <= 0 = plainReference
  | otherwise = bot $ \opponent -> retry opponent (reference (depth - 1)) 3

retry :: Bot -> Bot -> Int -> StrategyM Action
retry _ _ 0 = pure C
retry opponent counterfactual attempts = do
  result <- simulate opponent counterfactual
  case result of
    Just action -> pure action
    Nothing -> retry opponent counterfactual (attempts - 1)

submission :: Bot
submission = bot $ \opponent -> reciprocate opponent 3

reciprocate :: Bot -> Int -> StrategyM Action
reciprocate _ 0 = pure C
reciprocate opponent remaining = do
  response <- simulate opponent (reference 24)
  case response of
    Just D -> pure D
    _ -> reciprocate opponent (remaining - 1)
