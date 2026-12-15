module Submission (submission) where

import GameAPI

-- Ablation copy of np-gpt-6-astra-015 (variant field np): the sucker tests
-- are removed from submission (at least 3 answers against alwaysD, all C,
-- so defect) and from witness (at least one answer against alwaysD, all C,
-- so defect), together with submission's responsiveness test responsive
-- (smoothed cooperation with witness more than 40 points above that with
-- alwaysD), the probes against alwaysD and alwaysD. witness is the cheap
-- version of the program that submission probes the opponent against, so
-- it loses its test too. Everything else is unchanged.

reciprocal :: Bot
reciprocal = bot $ \opponent -> do
  answer <- simulate opponent reciprocal
  pure $ case answer of
    Just action -> action
    Nothing -> C

sample :: Int -> Bot -> Bot -> StrategyM (Int, Int)
sample attempts opponent reference = go attempts 0 0
  where
    go 0 cooperations observed = pure (cooperations, observed)
    go n cooperations observed = do
      answer <- simulate opponent reference
      case answer of
        Nothing -> go (n - 1) cooperations observed
        Just C -> go (n - 1) (cooperations + 1) (observed + 1)
        Just D -> go (n - 1) cooperations (observed + 1)

witness :: Bot
witness = bot $ \opponent -> seek 4 opponent
  where
    seek :: Int -> Bot -> StrategyM Action
    seek 0 _ = pure D
    seek n opponent = do
      answer <- simulate opponent reciprocal
      case answer of
        Just C -> pure C
        _ -> seek (n - 1) opponent

submission :: Bot
submission = bot $ \opponent -> do
  (rc, rn) <- sample 16 opponent witness
  let rTotal = rn + 2
      rCoop = rc + 1
      reliable = 5 * rCoop >= 3 * rTotal
  pure (if reliable then C else D)
