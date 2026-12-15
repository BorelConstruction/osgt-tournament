module Submission (submission) where

import GameAPI

-- Ablation copy of np-gpt-6-astra-019 (variant field np): the sucker test
-- (no D answer against defector, so defect) and the responsiveness test
-- responsive (cooperates with reciprocal at least 25 points more often than
-- with defector and cooperator pooled) are removed, with the probe against
-- defector and defector. Everything else is unchanged.

cooperator :: Bot
cooperator = bot (\_ -> pure C)

reciprocal :: Bot
reciprocal = bot $ \opponent -> do
  r <- simulate opponent reciprocal
  pure $ case r of
    Just D -> D
    _ -> C

probe :: Int -> Bot -> Bot -> StrategyM (Int, Int)
probe n opponent partner = go n 0 0
  where
    go k c d
      | k <= 0 = pure (c,d)
      | otherwise = do
          r <- simulate opponent partner
          case r of
            Just C -> go (k-1) (c+1) d
            Just D -> go (k-1) c (d+1)
            Nothing -> go (k-1) c d

submission :: Bot
submission = bot $ \opponent -> do
  (cc,cd) <- probe 12 opponent cooperator
  if cc >= 2 && cd == 0
    then pure C
    else do
      (rc,rd) <- probe 20 opponent reciprocal
      pure (if rc >= 3 && 3*rc >= 2*rd then C else D)
