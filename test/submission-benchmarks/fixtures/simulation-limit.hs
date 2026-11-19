module Submission (submission) where

import GameAPI

-- Calls simulate forever. Whether or not a call stops, the bot calls again,
-- so every run of this bot reaches the simulate-call limit.
submission :: Bot
submission = bot (const callForever)

callForever :: StrategyM Action
callForever = do
  _ <- simulate idle idle
  callForever

idle :: Bot
idle = bot (const (pure C))
