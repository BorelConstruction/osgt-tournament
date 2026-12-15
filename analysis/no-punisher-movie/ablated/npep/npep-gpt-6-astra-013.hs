module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gpt-6-astra-013 (variant field npep): decide's two
-- exploitation tests are removed, with the 12 probes against defector that
-- only they used: the sucker test (no D answer against defector, so defect)
-- and the responsiveness test (the opponent cooperates with reciprocal 6
-- less than 35 points more often than with defector, so defect). decide also
-- defines the self-model core, so the self-model loses both tests too.
-- defector is removed. Everything else is unchanged.

cooperator :: Bot
cooperator = bot (\_ -> pure C)

reciprocal :: Int -> Bot
reciprocal depth = bot $ \opponent ->
  if depth <= 0 then pure C else do
    friendly <- simulate opponent cooperator
    case friendly of
      Just C -> pure C
      _ -> do
        result <- simulate opponent (reciprocal (depth - 1))
        case result of
          Just D -> pure D
          _ -> pure C

sample :: Int -> Bot -> Bot -> Int -> Int -> StrategyM (Int, Int)
sample remaining opponent probe cs ds
  | remaining <= 0 = pure (cs, ds)
  | otherwise = do
      result <- simulate opponent probe
      case result of
        Nothing -> sample (remaining - 1) opponent probe cs ds
        Just C -> sample (remaining - 1) opponent probe (cs + 1) ds
        Just D -> sample (remaining - 1) opponent probe cs (ds + 1)

core :: Bot
core = bot decide

decide :: Bot -> StrategyM Action
decide opponent = do
  (goodC, goodD) <- sample 12 opponent (reciprocal 6) 0 0
  let goodN = goodC + goodD
      cooperative = 2 * goodC >= goodN
  pure (if goodN >= 2 && cooperative then C else D)

submission :: Bot
submission = bot $ \opponent -> do
  action <- decide opponent
  case action of
    D -> pure D
    C -> do
      check <- simulate opponent core
      case check of
        Just D -> pure D
        _ -> pure C
