module Submission (submission) where

import GameAPI

-- Ablation copy of np-gpt-6-astra-014 (variant field np): screen's sucker
-- test (`findDefection`: no D answer against defector in 5 tries, so
-- defect), findDefection and defector are removed. screen also defines the
-- self-model screeningBot, so the self-model loses the test too.
-- Everything else is unchanged.

cooperator :: Bot
cooperator = bot (\_ -> pure C)

reciprocal :: Bot
reciprocal = reciprocalAt 64

reciprocalAt :: Int -> Bot
reciprocalAt depth
  | depth <= 0 = cooperator
  | otherwise = bot (mirror depth 3)

mirror :: Int -> Int -> Bot -> StrategyM Action
mirror depth remaining opponent
  | remaining <= 0 = pure C
  | otherwise = do
      answer <- simulate opponent (reciprocalAt (depth - 1))
      case answer of
        Just action -> pure action
        Nothing -> mirror depth (remaining - 1) opponent

confirmCooperation :: Int -> Int -> Bot -> Bot -> StrategyM Bool
confirmCooperation needed remaining opponent probe
  | needed <= 0 = pure True
  | remaining <= 0 = pure False
  | otherwise = do
      answer <- simulate opponent probe
      case answer of
        Just D -> pure False
        Just C -> confirmCooperation (needed - 1) (remaining - 1) opponent probe
        Nothing -> confirmCooperation needed (remaining - 1) opponent probe

screen :: Bot -> StrategyM Action
screen opponent = do
  friendly <- confirmCooperation 4 9 opponent cooperator
  if friendly then pure C else do
    reciprocalFriendly <- confirmCooperation 4 9 opponent reciprocal
    pure (if reciprocalFriendly then C else D)

screeningBot :: Bot
screeningBot = bot screen

submission :: Bot
submission = bot $ \opponent -> do
  candidate <- screen opponent
  case candidate of
    D -> pure D
    C -> do
      prediction <- simulate opponent screeningBot
      pure $ case prediction of
        Just D -> D
        _ -> C
