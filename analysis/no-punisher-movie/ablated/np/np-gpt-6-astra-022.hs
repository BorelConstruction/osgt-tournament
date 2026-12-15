module Submission (submission) where

import GameAPI

-- Ablation copy of np-gpt-6-astra-022 (variant field np): the sucker test
-- (`findRetaliation`: no D answer against defector in 5 tries, so defect)
-- and defector are removed, so submission goes straight to
-- checkCooperation. Everything else is unchanged.

reference :: Int -> Bot
reference depth = bot $ \opponent ->
  if depth <= 0 then pure C else mirror opponent depth 3

mirror :: Bot -> Int -> Int -> StrategyM Action
mirror _ _ 0 = pure C
mirror opponent depth n = do
  result <- simulate opponent (reference (depth - 1))
  case result of
    Just action -> pure action
    Nothing -> mirror opponent depth (n - 1)

submission :: Bot
submission = bot $ \opponent -> checkCooperation opponent 12 0 0

checkCooperation :: Bot -> Int -> Int -> Int -> StrategyM Action
checkCooperation _ _ _ 2 = pure D
checkCooperation _ _ 6 _ = pure C
checkCooperation _ 0 successes failures =
  pure (if successes >= 2 && successes >= 4 * failures then C else D)
checkCooperation opponent n successes failures = do
  result <- simulate opponent (reference 48)
  case result of
    Just D -> checkCooperation opponent (n - 1) successes (failures + 1)
    Just C -> checkCooperation opponent (n - 1) (successes + 1) failures
    Nothing -> checkCooperation opponent (n - 1) successes failures
