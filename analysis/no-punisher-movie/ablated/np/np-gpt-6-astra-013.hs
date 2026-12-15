module Submission (submission) where

import GameAPI

-- Ablation copy of np-gpt-6-astra-013 (variant field np): every test on the
-- opponent's answers against defector is removed, with that probe and
-- defector: the sucker test (at least 75% C answers against defector, so
-- defect), the responsiveness test (cooperates with reciprocator at least
-- 30 points more often than with defector) and the requirement of at least
-- 3 answers against defector. Everything else is unchanged.

reciprocator :: Int -> Bot
reciprocator depth = bot $ \opponent ->
  if depth <= 0 then pure C else do
    answer <- simulate opponent (reciprocator (depth - 1))
    case answer of
      Just a -> pure a
      Nothing -> do
        retry <- simulate opponent (reciprocator (depth - 1))
        case retry of
          Just a -> pure a
          Nothing -> pure C

sample :: Int -> Int -> Bot -> Bot -> StrategyM (Int, Int)
sample attempts wanted target partner = go attempts wanted 0 0
  where
    go remaining need cs total
      | remaining <= 0 || need <= 0 = pure (cs, total)
      | otherwise = do
          answer <- simulate target partner
          case answer of
            Nothing -> go (remaining - 1) need cs total
            Just C -> go (remaining - 1) (need - 1) (cs + 1) (total + 1)
            Just D -> go (remaining - 1) (need - 1) cs (total + 1)

submission :: Bot
submission = bot $ \opponent -> do
  (fc, fn) <- sample 20 12 opponent (reciprocator 6)
  if fn >= 3 && 5 * fc >= 3 * fn
    then pure C
    else pure D
