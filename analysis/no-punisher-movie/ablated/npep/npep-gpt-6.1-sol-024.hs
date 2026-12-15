module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gpt-6.1-sol-024 (variant field npep): the sucker
-- test (`probe`: 2 C answers against defector within 3 tries and no D, so
-- defect), probe and defector are removed, so submission goes straight to
-- screen. Everything else is unchanged.

fair :: Bot
fair = bot $ \opponent -> do
  response <- simulate opponent fair
  pure $ case response of
    Just action -> action
    Nothing -> C

submission :: Bot
submission = bot $ \opponent -> screen opponent 3 False

screen :: Bot -> Int -> Bool -> StrategyM Action
screen _ 0 sawCooperation = pure (if sawCooperation then C else D)
screen opponent attempts sawCooperation = do
  response <- simulate opponent fair
  case response of
    Just D -> pure D
    Just C -> screen opponent (attempts - 1) True
    Nothing -> screen opponent (attempts - 1) sawCooperation
