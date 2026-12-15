module Submission (submission) where

import GameAPI

-- Ablation copy of np-gpt-6-astra-017 (variant field np): the sucker test
-- (fewer than 3 D answers against defector, or no more D than C answers
-- there, so defect) and the responsiveness test responsive (cooperates with
-- reciprocal at least 50 points more often than with defector) are
-- removed, with the probe against defector and defector. Everything else
-- is unchanged.

reciprocal :: Int -> Bot
reciprocal n = bot $ \opponent ->
  if n <= 0 then pure C else retry 3 opponent
  where
    retry :: Int -> Bot -> StrategyM Action
    retry k opponent = do
      result <- simulate opponent (reciprocal (n - 1))
      case result of
        Just action -> pure action
        Nothing -> if k > 1 then retry (k - 1) opponent else pure C

sample :: Int -> Bot -> Bot -> StrategyM (Int, Int)
sample n opponent probe = go n 0 0
  where
    go k cs ds
      | k <= 0 = pure (cs, ds)
      | otherwise = do
          result <- simulate opponent probe
          case result of
            Just C -> go (k - 1) (cs + 1) ds
            Just D -> go (k - 1) cs (ds + 1)
            Nothing -> go (k - 1) cs ds

submission :: Bot
submission = bot $ \opponent -> do
  (rc, _) <- sample 8 opponent (reciprocal 10)
  pure (if rc >= 3 then C else D)
