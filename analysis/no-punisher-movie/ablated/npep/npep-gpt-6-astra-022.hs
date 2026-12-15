module Submission (submission) where

import GameAPI

-- Ablation copy of npep-gpt-6-astra-022 (variant field npep): assess's two
-- exploitation tests are removed, with the 7 probes against defector that
-- only they used: the sucker test (no more D than C answers against
-- defector, so defect) and the responsiveness test (the opponent cooperates
-- with reference no more than 40 points more often than with defector, so
-- defect). assess also defines the self-model model, so the self-model loses
-- both tests too. defector is removed. Everything else is unchanged.

reference :: Bot
reference = bot $ \opponent -> do
  r <- simulate opponent reference
  pure $ case r of
    Just a -> a
    Nothing -> C

probe :: Int -> Bot -> Bot -> StrategyM (Int, Int)
probe n opponent counterfactual = go n 0 0
  where
    go k c d
      | k <= 0 = pure (c, d)
      | otherwise = do
          r <- simulate opponent counterfactual
          case r of
            Just C -> go (k-1) (c+1) d
            Just D -> go (k-1) c (d+1)
            Nothing -> go (k-1) c d

assess :: Bot -> StrategyM Action
assess opponent = do
  (cr, dr) <- probe 7 opponent reference
  pure $ if cr > dr then C else D

model :: Bot
model = bot assess

submission :: Bot
submission = bot $ \opponent -> do
  candidate <- assess opponent
  if candidate == D
    then pure D
    else do
      compatibility <- simulate opponent model
      pure $ if compatibility == Just D then D else C
