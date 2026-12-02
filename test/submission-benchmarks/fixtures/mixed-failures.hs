module Submission (submission) where

import GameAPI

-- Each time it is run, including inside a baseline's simulation, its first
-- random draw decides: with probability 1/20 it raises an error, with
-- probability 1/20 it calls simulate forever, and otherwise it defects. So
-- different matches fail in different ways; the development seeds fix which.
submission :: Bot
submission = bot $ \_ -> do
  roll <- uniform 20
  case roll of
    0 -> error "intentional failure on draw 0"
    1 -> callForever
    _ -> pure D

callForever :: StrategyM Action
callForever = do
  _ <- simulate idle idle
  callForever

idle :: Bot
idle = bot (const (pure C))
