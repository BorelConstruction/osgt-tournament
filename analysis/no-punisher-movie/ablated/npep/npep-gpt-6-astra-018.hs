module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gpt-6-astra-018 (variant field npep): the sucker
-- test (at least 2 C answers in 4 probes against defector and more C than D,
-- so defect) is removed. The probes against defector and defector are kept,
-- because the later exception for opponents that defect against cooperator
-- (rc > 0 && dc == 0 && dd >= 2) also uses them. Everything else is
-- unchanged.

defector :: Bot
defector = bot (\_ -> pure D)

cooperator :: Bot
cooperator = bot (\_ -> pure C)

reference :: Int -> Bot
reference depth = bot $ \opponent ->
  if depth <= 0 then pure C else do
    result <- simulate opponent (reference (depth - 1))
    pure $ case result of
      Just a -> a
      Nothing -> C

samples :: Int -> Bot -> Bot -> StrategyM (Int, Int)
samples n opponent probe = go n 0 0
  where
    go k cs ds
      | k <= 0 = pure (cs, ds)
      | otherwise = do
          result <- simulate opponent probe
          case result of
            Just C -> go (k - 1) (cs + 1) ds
            Just D -> go (k - 1) cs (ds + 1)
            Nothing -> go (k - 1) cs ds

submission :: Bot
submission = bot $ \opponent -> do
  (dc, dd) <- samples 4 opponent defector
  (rc, rd) <- samples 4 opponent (reference 3)
  if rc > 0 && rc >= 3 * rd
    then pure C
    else if rc > 0 && dc == 0 && dd >= 2
      then do
        (cc, cd) <- samples 2 opponent cooperator
        pure (if cc == 0 && cd == 2 then C else D)
      else pure D
