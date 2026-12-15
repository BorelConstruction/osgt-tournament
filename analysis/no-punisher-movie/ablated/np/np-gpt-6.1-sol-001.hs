module Submission (submission) where

import GameAPI

-- Ablation copy of np-gpt-6.1-sol-001 (variant field np): the sucker test (C
-- against defector, then C on a second probe or, after a cut-off, on a
-- third, so defect) and defector are removed. Everything else is unchanged.

submission :: Bot
submission = bot $ \opponent -> respond opponent

respond :: Bot -> StrategyM Action
respond opponent = do
  response <- simulate opponent reciprocal
  case response of
    Just action -> pure action
    Nothing -> backupResponse opponent 2

backupResponse :: Bot -> Int -> StrategyM Action
backupResponse opponent attempts
  | attempts <= 0 = pure C
  | otherwise = do
      response <- simulate opponent reference
      case response of
        Just action -> pure action
        Nothing -> backupResponse opponent (attempts - 1)

reciprocal :: Bot
reciprocal = bot respond

reference :: Bot
reference = bot $ \opponent -> do
  response <- simulate opponent reference
  case response of
    Just action -> pure action
    Nothing -> pure C
