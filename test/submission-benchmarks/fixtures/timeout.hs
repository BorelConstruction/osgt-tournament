module Submission (submission) where

import GameAPI

-- Each time it is run, including inside a baseline's simulation, its first
-- random draw decides: with probability 1/90 it never finishes, and otherwise
-- it defects. The development seeds fix which matches time out; the rate is
-- low because every timed-out match makes the test wait out the time limit.
submission :: Bot
submission = bot $ \_ -> do
  roll <- uniform 90
  if roll == 0 then spin else pure D

spin :: StrategyM Action
spin = do
  _ <- uniform 1
  spin
