module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gpt-6-astra-003 (variant field npep): the sucker test
-- (`generosity`: 3 C answers against defector within 6 tries and no D, so
-- defect), generosity and defector are removed, so submission goes straight
-- to reciprocity. Everything else is unchanged.

friendly :: Bot
friendly = bot $ \opponent -> do
  answer <- simulate opponent friendly
  pure $ case answer of
    Just a -> a
    Nothing -> C

submission :: Bot
submission = bot $ \opponent -> reciprocity opponent 10 0 0

reciprocity :: Bot -> Int -> Int -> Int -> StrategyM Action
reciprocity opponent remaining cs ds
  | ds >= 2 = pure D
  | cs >= 4 = pure C
  | remaining <= 0 = pure (if ds > cs then D else C)
  | otherwise = do
      answer <- simulate opponent friendly
      case answer of
        Just C -> reciprocity opponent (remaining - 1) (cs + 1) ds
        Just D -> reciprocity opponent (remaining - 1) cs (ds + 1)
        Nothing -> reciprocity opponent (remaining - 1) cs ds
