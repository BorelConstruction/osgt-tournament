module Submission (submission) where

import GameAPI

-- Ablation copy of np-gpt-6-astra-002 (variant field np): the sucker test
-- (fewer than 3 D answers in 16 probes against defector, so defect) is
-- removed, and so is the comparison with defector inside `responsive` (the
-- opponent's cooperation rate against the probe had to exceed its rate
-- against defector by more than 0.4; now the rate against the probe must
-- exceed 0.4, as the original required of an opponent that never cooperates
-- with defector). The probes against defector, which only these tests used,
-- and defector are removed. Everything else is unchanged.

cooperator :: Bot
cooperator = bot (\_ -> pure C)

reciprocator :: Int -> Bot
reciprocator depth
  | depth <= 0 = cooperator
  | otherwise = bot $ \opponent -> do
      first <- simulate opponent (reciprocator (depth-1))
      case first of
        Just a -> pure a
        Nothing ->
          if depth <= 6
            then pure C
            else do
              second <- simulate opponent (reciprocator (depth-1))
              pure (case second of
                      Just a -> a
                      Nothing -> C)

samples :: Int -> Bot -> Bot -> StrategyM (Int, Int)
samples n target probe = go n 0 0
  where
    go k c d
      | k <= 0 = pure (c,d)
      | otherwise = do
          result <- simulate target probe
          case result of
            Just C -> go (k-1) (c+1) d
            Just D -> go (k-1) c (d+1)
            Nothing -> go (k-1) c d

responsive :: (Int, Int) -> Bool
responsive (cc,cd) =
  let nc = cc + cd
  in nc >= 4 && 5 * cc > 2 * nc

submission :: Bot
submission = bot $ \opponent -> do
  friendly <- samples 16 opponent cooperator
  if responsive friendly
    then pure C
    else do
      reciprocal <- samples 16 opponent (reciprocator 10)
      pure (if responsive reciprocal then C else D)
