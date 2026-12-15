module Submission (submission) where

import GameAPI

-- Ablation copy of np-gpt-6.1-sol-018 (variant field np): the responsiveness
-- test (`pf - pd > 0.4`: defect unless the opponent's estimated rate of
-- cooperation with reciprocal exceeds its rate with alwaysD by more than
-- 0.4) is removed, with pd, the 10 probes against alwaysD that only it used
-- and alwaysD. The screen against reciprocal (pf > 0.6) is kept. Everything
-- else is unchanged.

reciprocal :: Bot
reciprocal = bot $ \opponent -> do
  answer <- simulate opponent reciprocal
  pure $ case answer of
    Just a -> a
    Nothing -> C

sample :: Int -> Bot -> Bot -> StrategyM (Int, Int)
sample n opponent reference = go n 0 0
  where
    go k c total
      | k <= 0 = pure (c, total)
      | otherwise = do
          answer <- simulate opponent reference
          case answer of
            Just C -> go (k-1) (c+1) (total+1)
            Just D -> go (k-1) c (total+1)
            Nothing -> go (k-1) c total

submission :: Bot
submission = bot $ \opponent -> do
  (cf, nf) <- sample 10 opponent reciprocal
  let pf = (fromIntegral cf + 1) / (fromIntegral nf + 2) :: Double
  pure $ if pf > 0.6 then C else D
