module Submission (submission) where

import GameAPI

-- Ablation copy of np-gpt-6-astra-003 (variant field np): the sucker test
-- (`test`: 3 C answers against defector within 5 tries and no D, so
-- defect) and defector are removed, so submission goes straight to assess.
-- Everything else is unchanged.

submission :: Bot
submission = bot $ \opponent -> assess 4 2 opponent

reference :: Bot
reference = bot $ \opponent -> do
  reply <- simulate opponent reference
  pure $ case reply of
    Just action -> action
    Nothing -> C

assess :: Int -> Int -> Bot -> StrategyM Action
assess 0 _ _ = pure C
assess _ 0 _ = pure C
assess attempts needed opponent = do
  reply <- simulate opponent reference
  case reply of
    Just D -> pure D
    Just C -> assess (attempts - 1) (needed - 1) opponent
    Nothing -> assess (attempts - 1) needed opponent
