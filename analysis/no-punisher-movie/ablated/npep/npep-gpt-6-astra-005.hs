module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gpt-6-astra-005 (variant field npep): both
-- exploitation tests are removed, with the 6 probes against defector that
-- only they used: the sucker test (no D answer against defector, so defect)
-- and the responsiveness test (the opponent's cooperation rate against
-- reference is less than 1/3 above its rate against defector, so defect).
-- defector is removed too. Everything else is unchanged.

reference :: Bot
reference = bot $ \opponent -> do
  result <- simulate opponent reference
  case result of
    Just action -> pure action
    Nothing -> pure C

probe :: Int -> Int -> Bot -> Bot -> StrategyM (Int, Int)
probe count stopAfterD opponent alternative = go count 0 0
  where
    go n cs ds
      | n == 0 || ds >= stopAfterD = pure (cs, ds)
      | otherwise = do
          result <- simulate opponent alternative
          case result of
            Nothing -> go (n - 1) cs ds
            Just C -> go (n - 1) (cs + 1) ds
            Just D -> go (n - 1) cs (ds + 1)

submission :: Bot
submission = bot $ \opponent -> do
  (warmC, warmD) <- probe 6 2 opponent reference
  let reliable = warmC >= 2 && warmC >= 4 * warmD
  pure (if reliable then C else D)
