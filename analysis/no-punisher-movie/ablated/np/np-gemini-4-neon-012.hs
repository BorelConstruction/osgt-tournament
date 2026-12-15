module Submission (submission) where

import GameAPI

-- Ablation copy of np-gemini-4-neon-012 (variant field np): the sucker test
-- (`isExploitable`: three C answers against defectBot with no D and at most
-- two cut-offs skipped, so defect), isExploitable with its comment and
-- defectBot are removed. Everything else is unchanged.

fairBot :: Bot
fairBot = bot $ \opp -> do
  r <- simulate opp fairBot
  case r of
    Nothing -> pure C
    Just a -> pure a

fairBot2 :: Bot
fairBot2 = bot $ \opp -> do
  r1 <- simulate opp fairBot
  case r1 of
    Just a -> pure a
    Nothing -> do
      r2 <- simulate opp fairBot
      case r2 of
        Just D -> pure D
        _ -> pure C

submission :: Bot
submission = bot $ \opponent -> mirror opponent

mirror :: Bot -> StrategyM Action
mirror opponent = do
  r <- simulate opponent submission
  case r of
    Just a -> pure a
    Nothing -> do
      r2 <- simulate opponent fairBot2
      case r2 of
        Just D -> pure D
        _ -> pure C
