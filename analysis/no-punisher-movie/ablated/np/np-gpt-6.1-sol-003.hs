module Submission (submission) where

import GameAPI

-- Ablation copy of np-gpt-6.1-sol-003 (variant field np): both exploitation
-- tests are removed, with the 12 probes against defector that only they used
-- and defector: the sucker test (at least 3 answers against defector, all C,
-- so defect) and the responsiveness test (the `- rate d` term: defect unless
-- the opponent's estimated rate of cooperation with grounded exceeds its
-- rate with defector by more than 0.4). The screen against grounded keeps
-- its 0.4 threshold, now on rate c alone. Everything else is unchanged.

cooperator :: Bot
cooperator = bot (\_ -> pure C)

reciprocal :: Bot
reciprocal = bot $ \opponent -> do
  result <- simulate opponent reciprocal
  pure (case result of
    Nothing -> C
    Just action -> action)

grounded :: Bot
grounded = bot $ \opponent -> do
  result <- simulate opponent cooperator
  case result of
    Just C -> pure C
    _ -> seek 3 opponent
  where
    seek :: Int -> Bot -> StrategyM Action
    seek 0 _ = pure D
    seek n opponent = do
      result <- simulate opponent reciprocal
      case result of
        Just C -> pure C
        _ -> seek (n-1) opponent

sample :: Int -> Bot -> Bot -> StrategyM (Int, Int)
sample n opponent other = go n 0 0
  where
    go 0 c t = pure (c,t)
    go k c t = do
      result <- simulate opponent other
      case result of
        Nothing -> go (k-1) c t
        Just C -> go (k-1) (c+1) (t+1)
        Just D -> go (k-1) c (t+1)

rate :: (Int, Int) -> Double
rate (c,n) = fromIntegral (c+1) / fromIntegral (n+2)

submission :: Bot
submission = bot $ \opponent -> do
  c <- sample 12 opponent grounded
  pure (if rate c > 0.4 then C else D)
