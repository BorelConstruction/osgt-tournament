module Submission (submission) where

import GameAPI

-- Ablation copy of npep-claude-opus-5-5-017 (variant field npep): the sucker
-- test (`probe`: 2 C answers against defector within 4 tries and no D, so
-- defect) and defector are removed. mirror and mirrorR, the bots the
-- opponent is simulated against, have no such test and are unchanged.
-- Everything else is unchanged.

-- Simple mirror: cooperates when its simulation is cut off.
mirror :: Bot
mirror = bot $ \opp -> do
  r <- simulate opp mirror
  case r of
    Just a -> pure a
    Nothing -> pure C

-- Mirror that retries once at its own level, then uses plain mirror deeper.
mirrorR :: Bot
mirrorR = bot $ \opp -> do
  r <- simulate opp mirror
  case r of
    Just a -> pure a
    Nothing -> do
      r2 <- simulate opp mirror
      case r2 of
        Just a -> pure a
        Nothing -> pure C

submission :: Bot
submission = bot $ \opp -> do
  r <- simulate opp mirrorR
  case r of
    Just a -> pure a
    Nothing -> do
      r2 <- simulate opp mirrorR
      case r2 of
        Just a -> pure a
        Nothing -> pure C
