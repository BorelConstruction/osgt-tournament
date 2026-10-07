module Submission (submission) where

import GameAPI

submission :: Bot
submission = bot (const spin)

spin :: StrategyM Action
spin = do
  _ <- uniform 1
  spin
