module Submission (submission) where

import GameAPI

-- Ablation copy of np-gpt-6.1-sol-007 (variant field np): the sucker tests
-- are removed from submission (at least 2 C answers against alwaysD and no D,
-- so defect) and from its self-model proxy (2 C answers against alwaysD, so
-- defect), together with proxy's probes. So is the sucker condition inside
-- willing (3 * dc <= dc + dd: an opponent that cooperated with alwaysD in
-- more than a third of its answers was not willing, so defect). The probes
-- against alwaysD in submission stay, because noEvidence and the rest of
-- willing (dc == 0 || fd == 0) use them. Everything else is unchanged.

alwaysD :: Bot
alwaysD = bot (\_ -> pure D)

friendly :: Bot
friendly = bot $ \opponent -> do
  result <- simulate opponent friendly
  pure $ case result of
    Just a -> a
    Nothing -> C

sample :: Int -> Int -> Bot -> Bot -> StrategyM (Int, Int)
sample attempts needed opponent probe
  | attempts <= 0 || needed <= 0 = pure (0, 0)
  | otherwise = do
      result <- simulate opponent probe
      case result of
        Nothing -> sample (attempts - 1) needed opponent probe
        Just action -> do
          (cs, ds) <- sample (attempts - 1) (needed - 1) opponent probe
          pure $ if action == C then (cs + 1, ds) else (cs, ds + 1)

proxy :: Bot
proxy = bot $ \opponent -> do
  result <- simulate opponent friendly
  pure $ case result of
    Just D -> D
    _ -> C

submission :: Bot
submission = bot $ \opponent -> do
  (dc, dd) <- sample 5 3 opponent alwaysD
  (fc, fd) <- sample 4 2 opponent proxy
  let noEvidence = dc + dd + fc + fd == 0
      willing = fc > 0 &&
        (dc == 0 || fd == 0)
  pure $ if noEvidence || willing then C else D
