module Submission (submission) where

import GameAPI

-- Ablation copy of np-gpt-6-astra-004 (variant field np): both exploitation
-- tests are removed, with the probes against alwaysD that only they used and
-- alwaysD itself: the sucker test (at least 5 answers against alwaysD, all C,
-- so defect) and the responsiveness test (the smoothed cooperation rate
-- against carefulMirror 6 is less than 0.25 above the rate against alwaysD,
-- so defect). The test pr >= 0.5 is kept. Everything else is unchanged.

plainMirror :: Bot
plainMirror = bot $ \opponent -> do
  result <- simulate opponent plainMirror
  pure $ case result of
    Just action -> action
    Nothing -> C

carefulMirror :: Int -> Bot
carefulMirror depth
  | depth <= 0 = plainMirror
  | otherwise = bot $ \opponent -> do
      let next = carefulMirror (depth - 1)
      first <- simulate opponent next
      case first of
        Just action -> pure action
        Nothing -> do
          second <- simulate opponent next
          pure $ case second of
            Just action -> action
            Nothing -> C

sample :: Bot -> Bot -> Int -> Int -> Int -> Int -> StrategyM (Int, Int)
sample opponent probe attempts wanted cooperations observations
  | attempts <= 0 || wanted <= 0 = pure (cooperations, observations)
  | otherwise = do
      result <- simulate opponent probe
      case result of
        Nothing -> sample opponent probe (attempts - 1) wanted cooperations observations
        Just action -> sample opponent probe (attempts - 1) (wanted - 1)
                         (cooperations + if action == C then 1 else 0) (observations + 1)

submission :: Bot
submission = bot $ \opponent -> do
  (cr, nr) <- sample opponent (carefulMirror 6) 18 12 0 0
  let pr = fromIntegral (cr + 2) / fromIntegral (nr + 3) :: Double
  pure (if pr >= 0.5 then C else D)
