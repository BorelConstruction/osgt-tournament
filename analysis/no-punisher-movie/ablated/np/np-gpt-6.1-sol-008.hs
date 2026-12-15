module Submission (submission) where

import GameAPI

-- Ablation copy of np-gpt-6.1-sol-008 (variant field np): the sucker test (two
-- C answers against defector, each probe retried up to twice after a
-- cut-off, so defect) and defector are removed. Everything else is
-- unchanged.

reciprocal :: Bot
reciprocal = bot $ \opponent -> do
  response <- simulate opponent reciprocal
  pure $ case response of
    Just a -> a
    Nothing -> C

probe :: Int -> Bot -> Bot -> StrategyM (Maybe Action)
probe n target other = do
  answer <- simulate target other
  case answer of
    Nothing | n > 0 -> probe (n - 1) target other
    _ -> pure answer

predict :: Bot -> StrategyM Action
predict opponent = do
  answer <- probe 2 opponent reciprocal
  pure $ case answer of
    Just a -> a
    Nothing -> C

submission :: Bot
submission = bot $ \opponent -> do
  a <- predict opponent
  b <- predict opponent
  if a == b then pure a else predict opponent
