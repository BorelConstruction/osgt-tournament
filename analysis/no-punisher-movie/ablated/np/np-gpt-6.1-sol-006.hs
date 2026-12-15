module Submission (submission) where

import GameAPI

-- Ablation copy of np-gpt-6.1-sol-006 (variant field np): the responsiveness
-- test (the `- exploited` term: defect unless the opponent's estimated rate
-- of cooperation with witness exceeds its rate with defector by more than
-- 0.5) is removed, with exploited, the 12 probes against defector that only
-- it used and defector. The screen against witness keeps its 0.5 threshold,
-- now on cooperative alone. Everything else is unchanged.

witness :: Bot
witness = bot $ \opponent -> do
  response <- simulate opponent witness
  pure $ case response of
    Just D -> D
    _ -> C

samples :: Integer -> Bot -> Bot -> StrategyM (Integer, Integer)
samples n opponent probe
  | n <= 0 = pure (0, 0)
  | otherwise = do
      response <- simulate opponent probe
      (cs, ds) <- samples (n - 1) opponent probe
      pure $ case response of
        Just C -> (cs + 1, ds)
        Just D -> (cs, ds + 1)
        Nothing -> (cs, ds)

submission :: Bot
submission = bot $ \opponent -> do
  (cc, cd) <- samples 12 opponent witness
  let cooperative = (fromInteger (cc + 3) / fromInteger (cc + cd + 4)) :: Double
  pure $ if cooperative > 0.5 then C else D
