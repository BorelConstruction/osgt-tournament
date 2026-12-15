module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gpt-6.1-sol-014 (variant field npep): decide's
-- sucker test (3 probes against defector, at least one C and no D, so
-- defect) is removed with its probes and defector. Those probes were also
-- used when both probes against reciprocal are cut off (then cooperate only
-- if the opponent never cooperated with defector); that use goes too, so
-- that case cooperates. decide also defines the counter copy core, so core
-- loses the test too. Everything else is unchanged.

reciprocal :: Bot
reciprocal = bot $ \opponent -> do
  answer <- simulate opponent reciprocal
  pure $ case answer of
    Just a -> a
    Nothing -> C

probe :: Int -> Bot -> Bot -> StrategyM (Int, Int)
probe n target offer = go n 0 0
  where
    go k cs ds
      | k <= 0 = pure (cs, ds)
      | otherwise = do
          answer <- simulate target offer
          case answer of
            Just C -> go (k - 1) (cs + 1) ds
            Just D -> go (k - 1) cs (ds + 1)
            Nothing -> go (k - 1) cs ds

core :: Bot
core = bot decide

decide :: Bot -> StrategyM Action
decide opponent = do
  (_, rd) <- probe 2 opponent reciprocal
  pure (if rd == 0 then C else D)

submission :: Bot
submission = bot $ \opponent -> do
  intention <- decide opponent
  case intention of
    D -> pure D
    C -> do
      answer <- simulate opponent core
      pure (if answer == Just D then D else C)
