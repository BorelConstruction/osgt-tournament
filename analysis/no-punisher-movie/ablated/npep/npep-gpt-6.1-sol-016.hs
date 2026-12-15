module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gpt-6.1-sol-016 (variant field npep): the sucker
-- test (`probe`: 3 probes against defector, no D and at least 2 C, so
-- defect), probe and defector are removed. The `screen` against reference
-- (2 D answers in 7, so defect) is kept. Everything else is unchanged.

reference :: Bot
reference = bot $ \opponent -> do
  first <- simulate opponent reference
  answer <- case first of
    Nothing -> simulate opponent reference
    _ -> pure first
  pure $ case answer of
    Just D -> D
    _ -> C

submission :: Bot
submission = bot $ \opponent -> do
  hostile <- screen opponent 7 0
  if hostile then pure D else do
    answer <- simulate opponent submission
    pure $ case answer of
      Just D -> D
      _ -> C

screen :: Bot -> Int -> Int -> StrategyM Bool
screen opponent remaining defections
  | defections >= 2 = pure True
  | remaining <= 0 = pure False
  | otherwise = do
      response <- simulate opponent reference
      screen opponent (remaining - 1) (defections + if response == Just D then 1 else 0)
