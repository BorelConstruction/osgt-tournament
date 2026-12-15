module Submission (submission) where

import GameAPI

-- Ablation copy of np-gpt-6-astra-006 (variant field np): the sucker test
-- (at least 2 answers against defector, all C, so defect) and the
-- responsiveness tests (willing and responsive also required the opponent
-- to cooperate with reciprocal at least 25 and 40 points more often than
-- with defector, so defect) are removed, with the probes against defector
-- that only they used, their no-answer default (hn == 0, so cooperate) and
-- defector. Everything else is unchanged.

reciprocal :: Bot
reciprocal = bot $ \opponent -> do
  r <- simulate opponent reciprocal
  pure $ case r of
    Just a -> a
    Nothing -> C

probe :: Int -> Bot -> Bot -> StrategyM [Action]
probe n opponent partner
  | n <= 0 = pure []
  | otherwise = do
      r <- simulate opponent partner
      rs <- probe (n-1) opponent partner
      pure $ case r of
        Nothing -> rs
        Just a -> a:rs

submission :: Bot
submission = bot $ \opponent -> do
  friendly <- probe 12 opponent reciprocal
  let fn = length friendly
      fc = length (filter (== C) friendly)
      willing = 5 * fc >= 4 * fn
      responsive = 2 * fc >= fn
  pure $ if fn == 0 || willing || responsive then C else D
