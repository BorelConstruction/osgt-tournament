module Submission (submission) where

import GameAPI

-- Ablation copy of np-gpt-6.1-sol-014 (variant field np): the sucker test (no
-- D in 10 probes against alwaysD, so defect) is removed, and so is the
-- defector side of the responsiveness test, which required the opponent's
-- cooperation rate against reciprocator to exceed its rate against alwaysD
-- by more than 2/5 (5 * (cc * nd - cd * nc) > 2 * nc * nd). The rate against
-- alwaysD, its evidence requirement nd >= 3, the 10 probes against alwaysD
-- and alwaysD go, so the copy cooperates when the opponent cooperated with
-- reciprocator in more than 2/5 of at least 3 answers (5 * cc > 2 * nc).
-- Everything else is unchanged.

reciprocator :: Bot
reciprocator = bot $ \opponent -> do
  result <- simulate opponent reciprocator
  pure (case result of
    Just action -> action
    Nothing -> C)

sample :: Int -> Bot -> Bot -> StrategyM (Int, Int)
sample n opponent probe = go n 0 0
  where
    go k c d
      | k <= 0 = pure (c, d)
      | otherwise = do
          result <- simulate opponent probe
          case result of
            Just C -> go (k - 1) (c + 1) d
            Just D -> go (k - 1) c (d + 1)
            Nothing -> go (k - 1) c d

submission :: Bot
submission = bot $ \opponent -> do
  (cc, dc) <- sample 10 opponent reciprocator
  let nc = cc + dc
      responsive = nc >= 3 &&
                   5 * cc > 2 * nc
  pure (if responsive then C else D)
