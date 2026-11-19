module Submission (submission) where

import GameAPI

-- Copy what the opponent does against this bot; cooperate when the simulation stops.
submission :: Bot
submission =
  bot
    ( \opponent -> do
        observed <- simulate opponent submission
        pure (maybe C id observed)
    )
