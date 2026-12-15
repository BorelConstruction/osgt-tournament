module Submission (submission) where

import GameAPI

-- Ablation copy of np-gpt-6-astra-018 (variant field np): the sucker test
-- (no D answer against defector, so defect) and the responsiveness test
-- (cooperates with handshake at least 40 points more often than with
-- defector) are removed, with the probe against defector and defector.
-- Everything else is unchanged.

cooperator :: Bot
cooperator = bot (\_ -> pure C)

handshake :: Int -> Bot
handshake 0 = cooperator
handshake n = bot $ \opponent -> do
  answer <- simulate opponent (handshake (n - 1))
  case answer of
    Just a -> pure a
    Nothing -> do
      retry <- simulate opponent (handshake (n - 1))
      pure $ case retry of
        Just a -> a
        Nothing -> C

sample :: Int -> Int -> Bot -> Bot -> StrategyM (Int, Int)
sample attempts wanted target probe = go attempts wanted 0 0
  where
    go a w c d
      | a <= 0 || w <= 0 = pure (c, d)
      | otherwise = do
          reply <- simulate target probe
          case reply of
            Nothing -> go (a - 1) w c d
            Just C -> go (a - 1) (w - 1) (c + 1) d
            Just D -> go (a - 1) (w - 1) c (d + 1)

submission :: Bot
submission = bot $ \opponent -> do
  (hc, hd) <- sample 15 10 opponent (handshake 16)
  let hn = hc + hd
  pure $ if hc >= 3 && hc * 3 >= hn * 2
    then C
    else D
