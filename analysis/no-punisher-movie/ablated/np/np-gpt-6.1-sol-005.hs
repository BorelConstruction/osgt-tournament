module Submission (submission) where

import GameAPI

-- Ablation copy of np-gpt-6.1-sol-005 (variant field np): the defector side
-- of the responsiveness test is removed. The test subtracted pd, the
-- opponent's smoothed cooperation rate against reject, from pc, its rate
-- against mirror, so an opponent that cooperated with reject about as often
-- as with mirror was defected against. pd, the 12 probes against reject and
-- reject go with it, so the copy cooperates when cc > 0 and pc > 0.25.
-- Everything else is unchanged.

mirror :: Bot
mirror = bot $ \opponent -> do
  first <- simulate opponent mirror
  case first of
    Just action -> pure action
    Nothing -> do
      second <- simulate opponent mirror
      pure $ case second of
        Just action -> action
        Nothing -> C

sample :: Integer -> Bot -> Bot -> StrategyM (Integer, Integer)
sample n target reference
  | n <= 0 = pure (0,0)
  | otherwise = do
      result <- simulate target reference
      (cs, total) <- sample (n-1) target reference
      pure $ case result of
        Just C -> (cs+1,total+1)
        Just D -> (cs,total+1)
        Nothing -> (cs,total)

submission :: Bot
submission = bot $ \opponent -> do
  (cc,cn) <- sample 12 opponent mirror
  let pc = fromIntegral (cc+2) / fromIntegral (cn+3) :: Double
  pure (if cc > 0 && pc > 0.25 then C else D)
