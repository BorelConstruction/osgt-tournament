module Submission (submission) where

import GameAPI

-- Ablation copy of np-gpt-6.1-sol-009 (variant field np): the sucker test
-- (unless the opponent defected against alwaysD in at least 3 of 6 probes
-- and at least twice as often as it cooperated, defect) and alwaysD are
-- removed, so submission goes straight to the probes against reciprocal.
-- Everything else is unchanged.

reciprocal :: Bot
reciprocal = bot $ \opponent -> do
  response <- simulate opponent reciprocal
  case response of
    Just a -> pure a
    Nothing -> do
      retry <- simulate opponent reciprocal
      pure (case retry of
        Just a -> a
        Nothing -> C)

sample :: Int -> Bot -> Bot -> StrategyM (Int, Int)
sample n opponent proxy
  | n <= 0 = pure (0, 0)
  | otherwise = do
      result <- simulate opponent proxy
      (cs, ds) <- sample (n - 1) opponent proxy
      pure (case result of
        Just C -> (cs + 1, ds)
        Just D -> (cs, ds + 1)
        Nothing -> (cs, ds))

submission :: Bot
submission = bot $ \opponent -> do
  (cc, dc) <- sample 3 opponent reciprocal
  pure (if cc > dc then C else D)
