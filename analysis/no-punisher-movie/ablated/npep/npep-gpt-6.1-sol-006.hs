module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gpt-6.1-sol-006 (variant field npep): the sucker
-- tests are removed from submission (3 probes against alwaysD, no more D
-- answers than C, so defect; this also defected when all 3 were cut off)
-- and from its self-model proxy (a C answer against alwaysD, so defect),
-- together with samples and alwaysD. Everything else is unchanged.

reference :: Bot
reference = bot $ \opponent -> do
  result <- simulate opponent reference
  pure $ case result of
    Just D -> D
    _ -> C

proxy :: Bot
proxy = bot $ \opponent -> do
  mutual <- simulate opponent reference
  pure $ case mutual of
    Just D -> D
    _ -> C

friendly :: Int -> Bool -> Bot -> StrategyM Bool
friendly n seenC opponent
  | n <= 0 = pure seenC
  | otherwise = do
      result <- simulate opponent reference
      case result of
        Just D -> pure False
        Just C -> friendly (n - 1) True opponent
        Nothing -> friendly (n - 1) seenC opponent

submission :: Bot
submission = bot $ \opponent -> do
  good <- friendly 2 False opponent
  if not good
    then pure D
    else do
      result <- simulate opponent proxy
      case result of
        Just D -> do
          confirmation <- simulate opponent proxy
          pure (if confirmation == Just D then D else C)
        _ -> pure C
