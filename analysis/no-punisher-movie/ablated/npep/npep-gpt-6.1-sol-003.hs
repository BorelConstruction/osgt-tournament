module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gpt-6.1-sol-003 (variant field npep): the sucker
-- test (4 probes against defector, at least 2 C answers or no D answer, so
-- defect) and defector are removed. samples and count stay, because the
-- screen against reference uses them. Everything else is unchanged.

reference :: Bot
reference = bot $ \opponent -> do
  result <- simulate opponent reference
  pure $ case result of
    Just a -> a
    Nothing -> C

samples :: Int -> Bot -> Bot -> StrategyM [Maybe Action]
samples n opponent partner
  | n <= 0 = pure []
  | otherwise = do
      a <- simulate opponent partner
      rest <- samples (n-1) opponent partner
      pure (a:rest)

count :: Action -> [Maybe Action] -> Int
count a xs = length (filter (== Just a) xs)

submission :: Bot
submission = bot $ \opponent -> do
  fs <- samples 3 opponent reference
  let cooperative = count C fs >= 2 && count D fs == 0
  pure (if cooperative then C else D)
