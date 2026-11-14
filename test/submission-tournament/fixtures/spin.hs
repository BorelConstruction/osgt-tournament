module Submission (submission) where

import GameAPI

-- Never returns an action.
submission :: Bot
submission = bot (const spin)

spin :: StrategyM Action
spin = do
  _ <- uniform 1
  spin
