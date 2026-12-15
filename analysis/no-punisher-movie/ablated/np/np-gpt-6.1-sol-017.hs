module Submission (submission) where

import GameAPI

-- Ablation copy of np-gpt-6.1-sol-017 (variant field np): the sucker test
-- (`probe`: 3 C answers against defector within 6 tries and no D, so defect)
-- and defector are removed. Everything else is unchanged.

submission :: Bot
submission = bot $ \opponent -> reciprocal 2 opponent

reciprocal :: Int -> Bot -> StrategyM Action
reciprocal attempts opponent
  | attempts <= 0 = pure C
  | otherwise = do
      response <- simulate opponent submission
      case response of
        Just action -> pure action
        Nothing -> reciprocal (attempts - 1) opponent
