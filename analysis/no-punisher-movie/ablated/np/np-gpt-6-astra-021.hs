module Submission (submission) where

import GameAPI

-- Ablation copy of np-gpt-6-astra-021 (variant field np): the sucker test
-- (`resistsDefection`: fewer than 3 D answers against alwaysD among the
-- first 10 answers within 32 tries, so defect) is removed from submission
-- and from screened, together with resistsDefection and alwaysD. screened
-- wraps the stand-ins for the program that submission probes the opponent
-- against (screened (fair 32), screened alwaysC), so they lose the test
-- too. Everything else is unchanged.

alwaysC :: Bot
alwaysC = bot (\_ -> pure C)

fair :: Int -> Bot
fair depth = bot $ \opponent ->
  if depth <= 0 then pure C else retry 4 opponent (fair (depth - 1))

retry :: Int -> Bot -> Bot -> StrategyM Action
retry remaining opponent reference = do
  result <- simulate opponent reference
  case result of
    Just action -> pure action
    Nothing -> if remaining <= 1
      then pure C
      else retry (remaining - 1) opponent reference

screened :: Bot -> Bot
screened continuation = bot $ \opponent -> retry 4 opponent continuation

reciprocates :: Bot -> Bot -> StrategyM Action
reciprocates opponent reference = go 48 0 0
  where
    go :: Int -> Int -> Int -> StrategyM Action
    go remaining cs ds
      | ds >= 4 = pure D
      | cs >= 13 = pure C
      | remaining <= 0 = pure (if cs >= 6 && cs >= 4 * ds then C else D)
      | otherwise = do
          result <- simulate opponent reference
          case result of
            Nothing -> go (remaining - 1) cs ds
            Just C -> go (remaining - 1) (cs + 1) ds
            Just D -> go (remaining - 1) cs (ds + 1)

submission :: Bot
submission = bot $ \opponent -> do
  result <- reciprocates opponent (screened (fair 32))
  if result == C then pure C
    else reciprocates opponent (screened alwaysC)
